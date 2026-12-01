# Shared by build-module.sh. Source from a shell running with `set -e`.
# BUILD.md is installed only after every build command succeeds.

build_fingerprint() {
    build_context=$(
        printf 'Marker schema: 1\nName: %s\nVersion: %s\nCommit: %s\nDirectory: %s\nBase: %s\n' \
            "$BUILD_NAME" "$BUILD_TAG" "$BUILD_COMMIT" "$BUILD_DIRECTORY" "$EPICS_BASE_PATH"
        printf 'Host: %s\nEPICS_HOST_ARCH: %s\nCC: %s\nCXX: %s\nCFLAGS: %s\nCXXFLAGS: %s\nCPPFLAGS: %s\nLDFLAGS: %s\n' \
            "$(uname -sm)" "${EPICS_HOST_ARCH-}" "${CC-}" "${CXX-}" \
            "${CFLAGS-}" "${CXXFLAGS-}" "${CPPFLAGS-}" "${LDFLAGS-}"
        sha256sum "$INSTALL_MAKEFILE" "$INSTALL_MODULE_FILE" "$INSTALL_STATE_FILE" || exit 1
        # Include tracked source/config edits as well as commonly ignored local
        # EPICS configuration files. BUILD.md itself must not affect its hash.
        git -C "$BUILD_DIRECTORY" diff --no-ext-diff --binary HEAD -- . ':!BUILD.md' || exit 1
        for build_config in \
            "$BUILD_DIRECTORY"/configure/RELEASE* \
            "$BUILD_DIRECTORY"/configure/CONFIG_SITE* \
            "$BUILD_DIRECTORY"/../RELEASE*local \
            "$BUILD_DIRECTORY"/../CONFIG_SITE*local
        do
            if [ -f "$build_config" ]; then
                sha256sum "$build_config" || exit 1
            fi
        done
        # The existing installer assumes installation paths contain no spaces.
        for build_dependency in $BUILD_DEPENDENCIES; do
            printf '\nDependency: %s\n' "$build_dependency"
            if ! grep -q '^Fingerprint: ' "$build_dependency/BUILD.md"; then
                echo "Missing build marker for $build_dependency" >&2
                exit 1
            fi
            cat "$build_dependency/BUILD.md" || exit 1
        done
    ) || return 1
    printf '%s\n' "$build_context" | sha256sum | cut -d ' ' -f 1
}

# Arguments: name directory reference repository [dependency directories...].
# References are release tags unless BUILD_REF_KIND=branch is set by the runner.
prepare_build() {
    BUILD_NAME=$1
    BUILD_DIRECTORY=$2
    BUILD_TAG=$3
    build_repository=$4
    shift 4
    BUILD_DEPENDENCIES="$*"
    BUILD_NEEDED=1

    if [ ! -e "$BUILD_DIRECTORY" ]; then
        mkdir -p "$(dirname "$BUILD_DIRECTORY")"
        git clone --depth 1 --branch "$BUILD_TAG" "$build_repository" "$BUILD_DIRECTORY"
    fi
    # Refuse to replace an existing installation with an unrelated checkout.
    if [ ! -e "$BUILD_DIRECTORY/.git" ]; then
        echo "$BUILD_DIRECTORY is not a Git checkout; refusing to replace it" >&2
        return 1
    fi
    build_previous_tag=$(sed -n 's/^Version: //p' "$BUILD_DIRECTORY/BUILD.md" 2>/dev/null || :)
    if [ "$build_previous_tag" != "$BUILD_TAG" ]; then
        rm -f "$BUILD_DIRECTORY/BUILD.md"
    fi
    if [ "${BUILD_REF_KIND:-tag}" = branch ]; then
        git -C "$BUILD_DIRECTORY" fetch --depth 1 "$build_repository" "$BUILD_TAG"
        build_target=$(git -C "$BUILD_DIRECTORY" rev-parse --verify 'FETCH_HEAD^{commit}')
    elif ! build_target=$(git -C "$BUILD_DIRECTORY" rev-parse --verify "refs/tags/$BUILD_TAG^{commit}" 2>/dev/null); then
        git -C "$BUILD_DIRECTORY" fetch --depth 1 origin tag "$BUILD_TAG"
        build_target=$(git -C "$BUILD_DIRECTORY" rev-parse --verify "refs/tags/$BUILD_TAG^{commit}")
    fi
    BUILD_COMMIT=$(git -C "$BUILD_DIRECTORY" rev-parse HEAD)
    if [ "$BUILD_COMMIT" != "$build_target" ]; then
        rm -f "$BUILD_DIRECTORY/BUILD.md"
        if ! git -C "$BUILD_DIRECTORY" diff --quiet || ! git -C "$BUILD_DIRECTORY" diff --cached --quiet; then
            echo "$BUILD_DIRECTORY has local changes; cannot switch to $BUILD_TAG" >&2
            return 1
        fi
        git -C "$BUILD_DIRECTORY" checkout --detach "$build_target"
        BUILD_COMMIT=$(git -C "$BUILD_DIRECTORY" rev-parse HEAD)
    fi

    if ! build_expected=$(build_fingerprint); then
        rm -f "$BUILD_DIRECTORY/BUILD.md"
        return 1
    fi
    build_previous=$(sed -n 's/^Fingerprint: //p' "$BUILD_DIRECTORY/BUILD.md" 2>/dev/null || :)
    if [ "$build_expected" = "$build_previous" ]; then
        echo "Skipping $BUILD_NAME $BUILD_TAG: BUILD.md matches"
        BUILD_NEEDED=0
    else
        # Remove the previous success flag before changing configuration or
        # building. A failed rebuild must not leave a success marker behind.
        rm -f "$BUILD_DIRECTORY/BUILD.md"
        echo "Building $BUILD_NAME $BUILD_TAG"
    fi
}

build_and_mark() {
    # EPICS does not track all changes to external headers/libraries. A stale
    # marker therefore requires a clean build, including for unmarked installs.
    make -C "$BUILD_DIRECTORY" clean
    make -C "$BUILD_DIRECTORY" -j
    make -C "$BUILD_DIRECTORY"
    if [ "$(git -C "$BUILD_DIRECTORY" rev-parse HEAD)" != "$BUILD_COMMIT" ]; then
        echo "$BUILD_DIRECTORY changed revision during the build" >&2
        return 1
    fi
    build_result=$(build_fingerprint)
    build_marker="$BUILD_DIRECTORY/.BUILD.md.tmp.$$"
    {
        printf '# %s build\n\nVersion: %s\nCommit: %s\n' "$BUILD_NAME" "$BUILD_TAG" "$BUILD_COMMIT"
        printf 'Built (UTC): %s\nBuild ID: %s-%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$(date -u '+%s')" "$$"
        printf 'Directory: %s\nEPICS Base: %s\n' "$BUILD_DIRECTORY" "$EPICS_BASE_PATH"
        printf '\nDependencies (path and version):\n'
        for build_dependency in $BUILD_DEPENDENCIES; do
            build_version=$(sed -n 's/^Version: //p' "$build_dependency/BUILD.md")
            printf -- '- %s: %s\n' "$build_dependency" "$build_version"
        done
        printf '\nFingerprint: %s\n' "$build_result"
    } > "$build_marker"
    mv -f "$build_marker" "$BUILD_DIRECTORY/BUILD.md"
}
