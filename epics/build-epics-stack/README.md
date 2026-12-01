# EPICS dependency installer

Run the Makefile from this directory or use `make -C script` from the repository
root. The default target is `all`, which installs every supported module through
the `ad`, `motor`, and `allmotion` targets. The `base` target builds EPICS Base,
autosave, and devIocStats. Every public module target includes this shared baseline, including
requests for autosave or devIocStats themselves. `epics-base` is the explicit
exception that builds only EPICS Base.

| Target | Additional modules beyond the baseline |
| --- | --- |
| `all` (default) | asyn, busy, sscan, calc, StreamDevice, motor, ADCore, allmotion IOC |
| `asyn` | asyn |
| `autosave`, `devIocStats`, `base` | None |
| `sscan` | sscan |
| `calc` | sscan, calc |
| `stream` | asyn, sscan, calc, StreamDevice |
| `motor` | asyn, sscan, calc, StreamDevice, motor |
| `allmotion` | asyn, sscan, calc, StreamDevice, allmotion IOC |
| `busy` | asyn, busy |
| `ad` | asyn, busy, sscan, calc, ADCore |

The support-module targets install libraries and support files. The `allmotion`
target additionally clones and builds the IOC from
`https://github.com/lijiece/allmotion.git` into `$(MODULES)/allmotion`.

For example:

```sh
make -C script DIR=/abc
```

`DIR` defaults to `/epics`, placing Base in `/epics/base` and modules in
`/epics/modules`. The example instead uses `/abc/base` and `/abc/modules`.
Individual `EPICS_BASE=...` and `MODULES=...` command-line overrides still take
precedence over the paths derived from `DIR`. Use absolute paths without spaces.
EPICS Base's release is selected by `EPICS_BASE_TAG` (default `R7.0.10`). Module
versions are read from the synApps configure repository, as in the original
installer. StreamDevice and devIocStats version strings are translated to their
upstream dotted Git tag format. devIocStats's sequencer-dependent test IOC is
disabled; its device support and databases are built.

## Allmotion IOC

For an allmotion installation with its required support modules:

```sh
make -C script allmotion DIR=/tmp
```

The executable is installed at
`/tmp/modules/allmotion/bin/<EPICS_HOST_ARCH>/allmotion` in this example.
`configure/RELEASE.local` sets the common `SUPPORT` root and paths for
`EPICS_BASE`, `CALC`, `ASYN`, `STREAMDEVICE`, `AUTOSAVE`, `SSCAN`, and
`DEVIOCSTATS`. The Base macro is named `EPICS_BASE`.

`ALLMOTION_REPO` selects the repository and `ALLMOTION_REF` selects its branch
(defaults: the URL above and `main`). Each invocation fetches the selected
reference. The marker records its actual commit and skips the build when that
commit, configuration, and dependency markers still match. An upstream update
triggers a rebuild; tracked local changes are preserved and block switching
commits. The target builds the GitHub source, including only changes that have
been committed and pushed there.

## File organization

- `Makefile` holds installation settings, exports them to the runner, and
  declares target dependencies and build order.
- `build-module.sh` builds one component: version lookup, system-package
  checks, module configuration, and build procedures live here.
- `build-state.sh` supplies the shared marker validation and recording functions.

Use the Makefile as the public interface. It invokes the runner once per
component; the runner does not resolve or build prerequisite modules itself.
All three files contribute to the build-marker fingerprint, so changes to the
shell procedures invalidate existing markers just as recipe changes do.

## Build markers

Each successfully built Base/module directory receives `BUILD.md`, containing:

- The selected release tag or branch reference and actual Git commit built.
- The build time and installation directory.
- Dependency installation paths and versions.
- A fingerprint of the source/configuration state, installer recipes, common
  compiler environment settings, and dependency build markers.

Subsequent targets check this fingerprint before changing configuration or
building. A matching marker prints a skip message. Version lookup still reads
the synApps catalog; the marker skips compilation, not version resolution.

A missing or stale marker causes a clean build. This also applies to an existing
checkout that has never been built by this installer. The previous marker is
removed before rebuilding; the replacement is written atomically only after
all build steps succeed. Dependency rebuilds invalidate downstream markers even
when the dependency version is unchanged.

To force a module rebuild, remove its `BUILD.md` before making the target again.
The marker records tracked source edits and local EPICS configuration files;
generated output directories are not checksummed. Manually deleting installed
libraries while retaining `BUILD.md` does not invalidate the marker.

The installer verifies that the checkout matches the selected release tag or
fetched branch commit. A clean checkout can switch releases. If a different release is requested while
tracked local changes exist, the installer stops rather than discarding them.
Resolve those changes before changing releases. This includes the configuration
patches applied by earlier installer runs.

## Installer checks

`tests/test_installer.py` exercises the real Makefile and Git operations using
temporary local repositories and mocked build commands. It checks baseline
dependencies, marker reuse, configuration/source/dependency invalidation, and
failed builds. It does not download modules, install system packages, compile
EPICS, or write under `/epics`.

```sh
python3 -m unittest discover -s tests -p test_installer.py -v
```
