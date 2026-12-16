# OrangeFox Beta Builder — miatoll

This repository uses Nihal-live's OrangeFox Builder and Yuki FT8756 touchscreen port, configured for the newer OrangeFox `fox_16.0` source line and a Beta build.

## Run a build

1. Open **Actions → OrangeFox - Build → Run workflow**.
2. Keep `BUILD_MODE` as `full` to build the Erabous + Yuki FT8756 kernel and recovery.
3. The defaults use manifest version `16.0`, One4Lots' `fox_16.0` miatoll tree, `FOX_BUILD_TYPE=Beta`, and the Erabous kernel `main` branch.
4. The default `RELEASE` option is off. Workflow artifacts are uploaded after the build; turn it on only when a GitHub Release is intended.

## Resource safeguards

- Recovery sync runs without disk-backed swap so source checkout gets the runner's free disk.
- `.repo` metadata is removed after sync; swap is then sized from remaining free space, up to 15 GiB, while reserving 8 GiB for build output.
- Recovery ccache is restored/saved between runs with a 1 GiB cap, but skipped when post-sync free space is below 12 GiB. The recovery build uses two workers; it falls back to no ccache for a recognized cache-filesystem error.
- Manifest sync logs disk and inode usage, treats ENOSPC as a clear terminal error, and does not retry a partial checkout.

## Touchscreen port

The kernel build applies the maintained Yuki FT8756 port from `ports/yuki-touchscreen/install.sh` before compiling. The recovery build then injects the freshly built kernel into the miatoll tree.

## Important

This is an unofficial Beta build. The branch is Android 16 (`fox_16.0`); `FOX_BUILD_TYPE=Beta` marks the build channel. Test boot, touch, decryption, and flashing on the target device before treating a build as release-ready.
