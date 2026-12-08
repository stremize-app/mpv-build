# mpv-build

LGPL v2.1 **libmpv** + **FFmpeg** for Apple platforms (iOS, tvOS, macOS arm64, macOS Intel).

Licensing is fixed in the scripts: FFmpeg uses `--disable-gpl --disable-nonfree`, mpv uses `-Dgpl=false`. Do not add GPL flags.

## Platforms

| Platform arg | SDK | Arch | Install prefix |
| --- | --- | --- | --- |
| `ios` | `iphoneos` | `arm64` | `dist/ios-arm64` |
| `tvos` | `appletvos` | `arm64` | `dist/tvos-arm64` |
| `macos` | `macosx` | `arm64` | `dist/macos-arm64` |
| `macos-intel` | `macosx` | `x86_64` | `dist/macos-x86_64` |

## Layout

Run everything from the **repo root** (parent of `scripts/`).

| Path | Role |
| --- | --- |
| `scripts/` | Numbered build steps, `fetch-sources.sh`, `build-all.sh`, verify/package |
| `cross/` | Meson cross / native files |
| `src/` | Pinned dependency checkouts (created by fetch) |
| `build/` | Per-platform intermediate build dirs |
| `dist/<platform>-<arch>/` | Installed libs / headers / stamps |
| `tools/` | Host helpers (e.g. decode smoke) |
| `testdata/` | Optional samples used by macOS verify |

FFmpeg and mpv come from the stremize-app forks. `fetch-sources.sh` clones them into the repo when missing:

- https://github.com/stremize-app/FFmpeg → `$ROOT/FFmpeg`
- https://github.com/stremize-app/mpv → `$ROOT/mpv`

Override destinations with env vars (same defaults in `scripts/env.sh`):

| Variable | Default | Notes |
| --- | --- | --- |
| `MPV_SRC` | `$ROOT/mpv` | Apple VO / AVFoundation tree |
| `FFMPEG_SRC` | `$ROOT/FFmpeg` | VideoToolbox Metal + Dolby Vision in-tree |
| `JOBS` | `sysctl -n hw.ncpu` | Parallelism |
| `DEVELOPER_DIR` | (Xcode default) | Set only if you need a non-default Xcode |
| `FORCE` | `0` | `1` clears stamps and rebuilds every step for that platform |
| `SKIP_LIBDOVI` | unset | Do **not** set for a full rebuild |

If the trees already live elsewhere, point at them instead of cloning the defaults:

```bash
export MPV_SRC="/path/to/mpv"
export FFMPEG_SRC="/path/to/FFmpeg"
```

## Prerequisites

- Xcode + Command Line Tools (`xcrun`, SDKs for the platforms you build)
- Homebrew (or equivalent) tools on `PATH`: `meson`, `ninja`, `pkg-config`, `cmake`, `python3`
- Rust: `cargo`, `rustup`, and `cargo-c` (`cargo install cargo-c`)
- Rust targets for the platforms you build, e.g.:
  - `aarch64-apple-ios`
  - `aarch64-apple-tvos`
  - `aarch64-apple-darwin`
  - `x86_64-apple-darwin` (for `macos-intel`)

Ensure Cargo and Homebrew bins are visible:

```bash
export PATH="${HOME}/.cargo/bin:/opt/homebrew/bin:${PATH}"
```

Optional: if Xcode is not the active developer directory:

```bash
export DEVELOPER_DIR="/path/to/Xcode.app/Contents/Developer"
```

## Step-by-step: first full build

### 1. Enter the repo root

```bash
cd /path/to/mpv-build
```

### 2. Configure the environment

```bash
export PATH="${HOME}/.cargo/bin:/opt/homebrew/bin:${PATH}"
# export DEVELOPER_DIR="..."   # only if needed
# export MPV_SRC="..."         # if not using the env.sh default
# export FFMPEG_SRC="..."      # if not using the env.sh default
```

### 3. Fetch pinned dependencies into `src/`

Clones/updates openssl, libxml2, freetype, fribidi, harfbuzz, libass, dav1d, libdovi, lcms2, shaderc, MoltenVK, libplacebo into `src/`. Also clones `FFmpeg` / `mpv` from stremize-app into the repo root when those folders are missing (or into `FFMPEG_SRC` / `MPV_SRC` if set).

```bash
./scripts/fetch-sources.sh
```

Pins live in `scripts/fetch-sources.sh` (`clone_pin …`). Edit there to bump a dependency version.

### 4. Build each platform (steps 01 → 14)

Order inside `build-all.sh`:

1. openssl  
2. libxml2  
3. freetype  
4. fribidi  
5. harfbuzz  
6. libass  
7. dav1d  
8. libdovi  
9. lcms2  
10. shaderc  
11. MoltenVK  
12. libplacebo  
13. FFmpeg  
14. mpv  

```bash
./scripts/build-all.sh ios
./scripts/build-all.sh tvos
./scripts/build-all.sh macos
./scripts/build-all.sh macos-intel
```

Completed steps leave stamps under the prefix, e.g. `dist/ios-arm64/.stamp-14-mpv`. Re-running skips stamped steps unless you force a rebuild.

Full rebuild of one platform (clear stamps, run every step including libdovi):

```bash
FORCE=1 ./scripts/build-all.sh ios
```

### 5. Package XCFrameworks

Requires the ios + tvos + macos slices you care about under `dist/`:

```bash
./scripts/15-package-xcframework.sh
```

### 6. Verify

```bash
./scripts/verify-all.sh
```

Or a single platform:

```bash
./scripts/verify.sh macos
```

## Same pipeline via Make

```bash
make help
make fetch
make ios          # or: tvos / macos / macos-intel
make platforms    # all four, sequential
make package
make verify
make all          # fetch + platforms + package + verify (honors stamps)
make from-scratch # FORCE=1 full rebuild of all platforms + package + verify
```

Overrides:

```bash
make from-scratch DEVELOPER_DIR="/path/to/Xcode.app/Contents/Developer"
make ios FORCE=1 JOBS=8
make all MPV_SRC="/path/to/mpv" FFMPEG_SRC="/path/to/FFmpeg"
```

Clean:

```bash
make clean       # remove dist/ and build/
make distclean   # also remove src/
```

## Partial rebuilds

Dependency cascade (rebuild from the changed library through mpv, then package):

`openssl → libxml2 → freetype → fribidi → harfbuzz → libass → dav1d → libdovi → lcms2 → shaderc → MoltenVK → libplacebo → FFmpeg → mpv → package`

Only rebuild mpv after editing `MPV_SRC`:

```bash
rm -f "dist/macos-arm64/.stamp-14-mpv"
./scripts/14-build-mpv.sh macos
```

Rebuild FFmpeg + mpv on device arm64 platforms after editing `FFMPEG_SRC`:

```bash
for p in ios tvos macos; do
  rm -f "dist/${p}-arm64/.stamp-13-ffmpeg" "dist/${p}-arm64/.stamp-14-mpv"
  ./scripts/build-all.sh "$p"
done
./scripts/15-package-xcframework.sh
./scripts/verify-all.sh
```

## libdovi

Step `08-build-libdovi.sh` needs `cargo`, `cargo-c`, and the matching Rust Apple targets. Full rebuilds **must** build libdovi — do not set `SKIP_LIBDOVI`.

`SKIP_LIBDOVI=1` is only a last-resort fallback when cargo-c is unavailable (marks the stamp without building; libplacebo then builds without dovi).

## Quick reference

```bash
export PATH="${HOME}/.cargo/bin:/opt/homebrew/bin:${PATH}"
# export DEVELOPER_DIR="..."
# export MPV_SRC="..." FFMPEG_SRC="..."

./scripts/fetch-sources.sh
./scripts/build-all.sh ios
./scripts/build-all.sh tvos
./scripts/build-all.sh macos
./scripts/build-all.sh macos-intel
./scripts/15-package-xcframework.sh
./scripts/verify-all.sh
```
