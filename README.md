# OrangeFox Beta Builder — miatoll

This repository uses Nihal-live's OrangeFox Builder and Yuki FT8756 touchscreen port, configured for OrangeFox R12.1 (`fox_12.1`) and a Beta build.

## Run a build

1. Open **Actions → OrangeFox - Build → Run workflow**.
2. Keep `BUILD_MODE` as `full` to build the Erabous + Yuki FT8756 kernel and recovery.
3. The defaults use OrangeFox R12.1 manifest version `12.1`, the upstream OrangeFox miatoll device tree at `OrangeFox/device/miatoll` (`fox_12.1`), `FOX_BUILD_TYPE=Beta`, and the Erabous kernel `main` branch.
4. The default `RELEASE` option is off. Workflow artifacts are uploaded after the build; turn it on only when a GitHub Release is intended.

## Resource safeguards

- Recovery sync runs without disk-backed swap so source checkout gets the runner's free disk.
- `.repo` metadata is removed after sync; swap is then sized from remaining free space, up to 8 GiB, reserving 9 GiB for build output and leaving the rest available for ccache.
- Recovery ccache is restored and saved between runs. Its maximum size is calculated from the free space after sync/cache restore, reserving the planned swap and 9 GiB for build outputs; if the remaining safe cache budget is under 1 GiB, ccache is skipped. A recognized cache-filesystem error retries compilation without ccache while preserving the cache directory.
- The R12.1 test build removes only fs_mgr's `--debug-cache` tracing argument from both F2FS fsck paths; automatic check/repair (`-a`/`-f`) and its 10,000-entry cache stay enabled.
- Cache persistence bridges runner jobs with a one-day workflow artifact, then saves to the repository Actions cache. If artifact export fails, it direct-saves to Actions cache; if cache saving also fails, it keeps a GitHub Release asset as the last-resort repository backup. A later build automatically restores that Release backup on an Actions-cache miss. The backup is replaced per device/manifest to avoid Git history growth.
- If the artifact has expired or cannot be downloaded, dispatch `OrangeFox-Compile.yml` with `CACHE_RETRY_RUN_ID` set to the original build run ID. This runs only cache recovery/save jobs, without rebuilding kernel or recovery.
- Manifest sync is depth-1, removes only known unrelated reference/web/NAS projects, and keeps the required Android clang/fox-rust projects. It uses the roomier separate `/mnt` mount when available, preflights source-disk headroom, and treats ENOSPC as a terminal error instead of retrying a partial checkout.

## Touchscreen port

The kernel build applies the maintained Yuki FT8756 port from `ports/yuki-touchscreen/install.sh` before compiling. The recovery build then injects the freshly built kernel into the miatoll tree.

## Important

This is an unofficial Beta build. The target is OrangeFox R12.1 (`fox_12.1`); `FOX_BUILD_TYPE=Beta` marks the build channel. Test boot, touch, decryption, and flashing on the target device before treating a build as release-ready.
