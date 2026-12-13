# Port audit and supplied-log timeline

## Log facts (prior Imperial-X build)

- `0.942s`: Focaltech SPI probe creates `input1`; DT reports FT8756, IRQ GPIO 9,
  reset GPIO 8.
- `1.000s`: boot-ID/chip detection succeeds (`0x8756`); IRQ 235 is registered.
- `3.548s`: `focaltech_ts_fw_huaxing.bin` is requested (180224 bytes).
- `3.657s`: firmware download reports success; at `3.710s`, the post-download
  single-register read returns `0x87`.
- `4.780s`: first ESD `get_chip_id` check reports three failed reads and asks
  for a TP reset; this repeats through the captured log.
- `6.060s`: the old forced-reinit experiment runs, after those ESD failures had
  already begun. It is not the cause of the first observed failure and is
  removed from the build.

These entries narrow the failure to the post-probe/firmware runtime, but do not
prove whether the electrical bus, firmware state, IRQ path, or recovery reset
sequence is the ultimate fault. The log does not contain a `getevent` capture,
so it also cannot establish whether touch reports reached Linux input.

## Source comparison (Yuki `Yuki` vs Imperial-X `16-24012026`)

- Both trees have the FT8756 SPI driver and request the Huaxing firmware file;
  the Yuki source is not just an ESD toggle.
- Yuki has ESD checking enabled, and enables the driver-side touch-work,
  palm/grip, and auto-upgrade features. Imperial-X had ESD and those optional
  touch services disabled/removed in its source/config.
- Yuki's driver integrates LCT helper services and adds resume/feature handling
  absent from the Imperial-X copy. Those helper implementations are included
  in the port; the unrelated `aaabbb` settings UI remains off.
- The source also registers a Yuki-only device-level gesture/fingerprint
  recovery callback (`set_touchpanel_recovery_callback`). It has no definition
  in the Imperial-X touchscreen tree and is not needed in OrangeFox recovery,
  so that optional registration is omitted to avoid an unresolved kernel
  symbol. This is separate from the FT8756 touch reporting/IRQ path.
- Yuki's driver tree includes additional embedded Huaxing firmware variants.
  Both versions request `/vendor/firmware/focaltech_ts_fw_huaxing.bin` first,
  so the embedded arrays are fallback, not proof of the firmware mismatch.

## Port/build guardrails

The installer replaces only `ft8756_spi`, brings over the six required
`lct_tp_*` helper implementations, and keeps Imperial-X for every other kernel
component. It adapts Yuki's Kconfig and every nested Makefile to the Imperial
`TOUCHSCREEN_FTS_SPI` symbol. The recovery build starts with the Imperial-X
miatoll defconfig and changes only the minimal touchscreen settings; it does
not discard recovery storage, crypto, USB, or display support.

Validation sequence: apply the port to a clean Imperial-X checkout; run the
`kernel-only` workflow; inspect its full `kernel_build.log` for effective
`CONFIG_TOUCHSCREEN_*` values and driver compile/link completion; only after
that passes, run `full` to produce recovery. Runtime acceptance still requires
booting the image and capturing `getevent -pl`, event data while touching, and
Focaltech/IRQ logs.
