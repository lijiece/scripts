#!/bin/sh
# Build one component. script/Makefile controls dependency order and exports
# configuration; this script owns shell procedures and module-specific setup.
set -e

usage() {
    echo "Usage: $0 {epics-base|autosave|devIocStats|asyn|busy|sscan|calc|stream|ad|motor|allmotion|clean}" >&2
}

if [ "$#" -ne 1 ]; then
    usage
    exit 2
fi
case "$1" in
    epics-base|autosave|devIocStats|asyn|busy|sscan|calc|stream|ad|motor|allmotion|clean) ;;
    *) usage; exit 2 ;;
esac

: "${EPICS_BASE:?Run this script through script/Makefile}"
: "${MODULES:?Run this script through script/Makefile}"
: "${EPICS_BASE_TAG:?Run this script through script/Makefile}"
: "${EPICS_BASE_REPO:?Run this script through script/Makefile}"
: "${SYNAPPS_CONFIG_REPO:?Run this script through script/Makefile}"

script_directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
INSTALL_MAKEFILE=${INSTALL_MAKEFILE:-$script_directory/Makefile}
INSTALL_MODULE_FILE=$script_directory/build-module.sh
INSTALL_STATE_FILE=$script_directory/build-state.sh
EPICS_BASE_PATH=$EPICS_BASE
. "$INSTALL_STATE_FILE"

# The subshell scopes the catalog checkout and its cleanup trap to this lookup.
get_version() (
    set -e
    version_tmp=$(mktemp -d)
    trap 'rm -rf "$version_tmp"' 0
    git clone --depth 1 "$SYNAPPS_CONFIG_REPO" "$version_tmp/configure" >/dev/null
    RAW=$(sed -n "s/^$1=//p" "$version_tmp/configure/RELEASE")
    CLEAN=$(printf '%s' "$RAW" | sed -E 's/\$\([A-Z_]+\)\///')
    VER=$(printf '%s' "$CLEAN" | sed -E 's/^[^-]+-//')
    test -n "$VER" || { echo "Cannot determine $1 version from synApps" >&2; exit 1; }
    printf '%s\n' "$VER"
)

prepare_module() {
    prepare_name=$1
    prepare_tag=$2
    prepare_repository=$3
    shift 3
    prepare_build "$prepare_name" "$MODULES/$prepare_name" "$prepare_tag" "$prepare_repository" "$@"
    if [ "$BUILD_NEEDED" = 0 ]; then
        exit 0
    fi
}

# Use one support root throughout the dependency tree. Upstream RELEASE files
# often contain a developer's absolute path; leaving just one in place makes
# EPICS's cross-module consistency check fail in downstream modules.
write_release() {
    grep -Fq -- '-include $(TOP)/configure/RELEASE.local' "$BUILD_DIRECTORY/configure/RELEASE" || \
        printf '\n-include $(TOP)/configure/RELEASE.local\n' >> "$BUILD_DIRECTORY/configure/RELEASE"
    {
        printf 'EPICS_BASE=%s\nSUPPORT=%s\n' "$EPICS_BASE" "$MODULES"
        for release_setting do
            printf '%s\n' "$release_setting"
        done
    } > "$BUILD_DIRECTORY/configure/RELEASE.local"
}

ensure_tirpc() {
    if [ ! -f /usr/include/tirpc/rpc/rpc.h ]; then
      if command -v apt >/dev/null; then
        sudo apt update && sudo apt install -y libtirpc-dev
      elif command -v dnf >/dev/null; then
        sudo dnf install -y libtirpc-devel
      else
        echo "Install libtirpc manually"; exit 1
      fi
    fi
}

ensure_hdf5() {
    if [ ! -f /usr/include/hdf5/serial/hdf5.h ]; then
      if command -v apt >/dev/null; then
        sudo apt update && sudo apt install -y libhdf5-dev
      elif command -v dnf >/dev/null; then
        sudo dnf install -y hdf5-devel
      else
        echo "Install HDF5 development package manually"; exit 1
      fi
    fi
}

ensure_libxml2() {
    if [ ! -f /usr/include/libxml2/libxml/parser.h ]; then
      if command -v apt >/dev/null; then
        sudo apt update && sudo apt install -y libxml2-dev
      elif command -v dnf >/dev/null; then
        sudo dnf install -y libxml2-devel
      else
        echo "Install libxml2 development package manually"; exit 1
      fi
    fi
}

# Workaround for Base R7.0.8 and earlier; R7.0.9+ includes upstream PR #517.
fix_fortify_source() {
    MAJMIN=$(echo ${EPICS_BASE_TAG} | sed -E 's/^R//;s/\.[0-9]+$//')
    PATCH=$(echo ${EPICS_BASE_TAG} | sed -E 's/^R[0-9]+\.[0-9]+\.//')
    if [ "$MAJMIN" = "7.0" ] && [ "$PATCH" -le 8 ] 2>/dev/null; then
      CFGFILE=${EPICS_BASE}/configure/os/CONFIG_SITE.linux-x86_64.linux-x86_64
      if [ -f "$CFGFILE" ] && ! grep -q 'FORTIFY_SOURCE' "$CFGFILE"; then
        echo "" >> "$CFGFILE"
        echo "# Workaround: _FORTIFY_SOURCE=3 (GCC 14 / Ubuntu 24.04 default)" >> "$CFGFILE"
        echo "# misidentifies EPICS record-type upcasts as buffer overflows." >> "$CFGFILE"
        echo "# Fixed upstream in epics-base PR #517 (post-R7.0.8)." >> "$CFGFILE"
        echo "USR_CFLAGS   += -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2" >> "$CFGFILE"
        echo "USR_CXXFLAGS += -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2" >> "$CFGFILE"
      fi
    fi
}

build_base() {
    prepare_build "EPICS Base" "${EPICS_BASE}" "${EPICS_BASE_TAG}" "${EPICS_BASE_REPO}"
    if [ "$BUILD_NEEDED" = 0 ]; then exit 0; fi
    fix_fortify_source
    build_and_mark
}

build_autosave() {
    AUTOSAVE=$(get_version AUTOSAVE)
    prepare_module "autosave" "$AUTOSAVE" "https://github.com/epics-modules/autosave.git" "${EPICS_BASE}"
    write_release
    build_and_mark
}

# Upstream 3.1.16 has no RELEASE.local include and enables a sequencer test IOC.
build_iocstats() {
    DEVIOCSTATS=$(get_version DEVIOCSTATS)
    IOCSTATS_TAG=$(printf '%s' "$DEVIOCSTATS" | tr '-' '.')
    prepare_module "devIocStats" "$IOCSTATS_TAG" "https://github.com/epics-modules/iocStats.git" "${EPICS_BASE}"
    write_release 'SNCSEQ=' 'MAKE_TEST_IOC_APP=NO'
    build_and_mark
}

build_asyn() {
    ASYN=$(get_version ASYN)
    prepare_module "asyn" "$ASYN" "https://github.com/epics-modules/asyn.git" "$EPICS_BASE" "$MODULES/autosave" "$MODULES/devIocStats"
    ensure_tirpc
    write_release 'IPAC=' 'SNCSEQ='
    mkdir -p ${MODULES}/asyn/configure
    grep -Fxq 'USR_CPPFLAGS += -I/usr/include/tirpc' ${MODULES}/asyn/configure/CONFIG_SITE || \
      echo "USR_CPPFLAGS += -I/usr/include/tirpc" >> ${MODULES}/asyn/configure/CONFIG_SITE
    grep -Fxq 'USR_SYS_LIBS += tirpc' ${MODULES}/asyn/configure/CONFIG_SITE || \
      echo "USR_SYS_LIBS += tirpc" >> ${MODULES}/asyn/configure/CONFIG_SITE
    sed -i "/test.*App/d" ${MODULES}/asyn/Makefile || true
    build_and_mark
}

build_busy() {
    BUSY=$(get_version BUSY)
    prepare_module "busy" "$BUSY" "https://github.com/epics-modules/busy.git" "$EPICS_BASE" "$MODULES/autosave" "$MODULES/devIocStats" "${MODULES}/asyn"
    write_release "ASYN=$MODULES/asyn" "AUTOSAVE=$MODULES/autosave" "BUSY=$MODULES/busy"
    build_and_mark
}

build_sscan() {
    SSCAN=$(get_version SSCAN)
    prepare_module "sscan" "$SSCAN" "https://github.com/epics-modules/sscan.git" "$EPICS_BASE" "$MODULES/autosave" "$MODULES/devIocStats"
    write_release 'SNCSEQ='
    if [ -f "${MODULES}/sscan/sscanApp/src/saveData_writeXDR.c" ]; then
      grep -q '^#include <shareLib.h>' "${MODULES}/sscan/sscanApp/src/saveData_writeXDR.c" || \
        sed -i '1i #include <shareLib.h>' "${MODULES}/sscan/sscanApp/src/saveData_writeXDR.c"
    fi
    build_and_mark
}

build_calc() {
    CALC=$(get_version CALC)
    prepare_module "calc" "$CALC" "https://github.com/epics-modules/calc.git" "$EPICS_BASE" "$MODULES/autosave" "$MODULES/devIocStats" "${MODULES}/sscan"
    write_release "SSCAN=$MODULES/sscan" 'SNCSEQ='
    build_and_mark
}

# synApps uses 2-8-16; StreamDevice uses the Git tag 2.8.16.
build_stream() {
    STREAM=$(get_version STREAM)
    STREAM_TAG=$(printf '%s' "$STREAM" | tr '-' '.')
    prepare_module "stream" "$STREAM_TAG" "https://github.com/paulscherrerinstitute/StreamDevice.git" "$EPICS_BASE" "$MODULES/autosave" "$MODULES/devIocStats" "${MODULES}/asyn" "${MODULES}/calc" "${MODULES}/sscan"
    write_release "ASYN=$MODULES/asyn" "CALC=$MODULES/calc" "SSCAN=$MODULES/sscan" 'PCRE='
    build_and_mark
}

build_ad() {
    AD=$(get_version AREA_DETECTOR)
    prepare_module "ADCore" "$AD" "https://github.com/areaDetector/ADCore.git" "$EPICS_BASE" "$MODULES/autosave" "$MODULES/devIocStats" "${MODULES}/asyn" "${MODULES}/busy" "${MODULES}/sscan" "${MODULES}/calc"
    ensure_hdf5
    ensure_libxml2
    write_release "ASYN=$MODULES/asyn"
    CFGSITE=${MODULES}/ADCore/configure/CONFIG_SITE
    if ! grep -q 'WITH_HDF5' "$CFGSITE" 2>/dev/null; then
      echo ""                                        >> "$CFGSITE"
      echo "# HDF5 plugin support (system libhdf5-dev)" >> "$CFGSITE"
      echo "WITH_HDF5     = YES"                     >> "$CFGSITE"
      echo "HDF5_EXTERNAL = YES"                     >> "$CFGSITE"
      if [ -d /usr/include/hdf5/serial ]; then
        echo "HDF5_INCLUDE  = /usr/include/hdf5/serial"           >> "$CFGSITE"
        echo "HDF5_LIB      = /usr/lib/x86_64-linux-gnu/hdf5/serial" >> "$CFGSITE"
      fi
      echo "WITH_NETCDF  = NO"  >> "$CFGSITE"
      echo "WITH_NEXUS   = NO"  >> "$CFGSITE"
      echo "WITH_TIFF    = NO"  >> "$CFGSITE"
      echo "WITH_JPEG    = NO"  >> "$CFGSITE"
      echo "WITH_SZIP    = NO"  >> "$CFGSITE"
      echo "WITH_BLOSC   = NO"  >> "$CFGSITE"
      echo "WITH_BITSHUFFLE = NO" >> "$CFGSITE"
      echo "WITH_GRAPHICSMAGICK = NO" >> "$CFGSITE"
    fi
    if ! grep -q '^XML2_EXTERNAL' "$CFGSITE" 2>/dev/null; then
      echo "XML2_EXTERNAL = YES" >> "$CFGSITE"
    fi
    if ! grep -q '^XML2_INCLUDE' "$CFGSITE" 2>/dev/null; then
      echo "XML2_INCLUDE = /usr/include/libxml2" >> "$CFGSITE"
    fi
    PLUGMK=${MODULES}/ADCore/ADApp/pluginSrc/Makefile
    sed -i 's/-DH5_NO_DEPRECATED_SYMBOLS -DH5Gopen_vers=2/-DH5Gopen_vers=2/' "$PLUGMK" || true
    build_and_mark
}

build_motor() {
    MOTOR=$(get_version MOTOR)
    prepare_module "motor" "$MOTOR" "https://github.com/epics-modules/motor.git" "$EPICS_BASE" "$MODULES/autosave" "$MODULES/devIocStats" "${MODULES}/asyn"
    grep -q '^#include <shareLib.h>' ${MODULES}/motor/motorApp/MotorSrc/motordrvCom.h || \
      sed -i '1i #include <shareLib.h>' ${MODULES}/motor/motorApp/MotorSrc/motordrvCom.h
    rm -rf ${MODULES}/motor/modules/motor* || true
    sed -i "/^SUBMODULES/d" ${MODULES}/motor/modules/Makefile || true
    sed -i "/ifdef IPAC/,/endif/d" ${MODULES}/motor/modules/Makefile || true
    sed -i "/ifdef MX/,/endif/d" ${MODULES}/motor/modules/Makefile || true
    sed -i "/ifdef LUA/,/endif/d" ${MODULES}/motor/modules/Makefile || true
    write_release "ASYN=$MODULES/asyn" 'IPAC=' 'SNCSEQ=' 'BUSY='
    build_and_mark
}

build_allmotion() {
    : "${ALLMOTION_REPO:?Run this script through script/Makefile}"
    : "${ALLMOTION_REF:?Run this script through script/Makefile}"
    # Fetch the selected upstream branch on each invocation and include the
    # actual commit in its marker fingerprint.
    BUILD_REF_KIND=branch
    prepare_module "allmotion" "$ALLMOTION_REF" "$ALLMOTION_REPO" \
        "$EPICS_BASE" "$MODULES/autosave" "$MODULES/devIocStats" \
        "$MODULES/asyn" "$MODULES/sscan" "$MODULES/calc" "$MODULES/stream"
    write_release "CALC=$MODULES/calc" "ASYN=$MODULES/asyn" \
        "STREAMDEVICE=$MODULES/stream" "AUTOSAVE=$MODULES/autosave" \
        "SSCAN=$MODULES/sscan" "DEVIOCSTATS=$MODULES/devIocStats" 'SNCSEQ=' 'IPAC='
    build_and_mark
}

# No dependencies are built here: all ordering remains visible in the Makefile.
case "$1" in
    epics-base) build_base ;;
    autosave) build_autosave ;;
    devIocStats) build_iocstats ;;
    asyn) build_asyn ;;
    busy) build_busy ;;
    sscan) build_sscan ;;
    calc) build_calc ;;
    stream) build_stream ;;
    ad) build_ad ;;
    motor) build_motor ;;
    allmotion) build_allmotion ;;
    clean) rm -rf "$MODULES" ;;
esac
