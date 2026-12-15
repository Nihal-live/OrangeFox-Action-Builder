# Yuki FT8756 touchscreen port for miatoll.

The recovery build keeps Imperial-X (``) as its kernel base and overlays the pinned Yuki FT8756 driver.

`install.sh` replaces the complete `drivers/input/touchscreen/ft8756_spi`
directory including driver files and adds only the
six `lct_tp_*` helper implementations referenced by that driver. It does not
replace the rest of kernel tree or add other touchscreen drivers. The
Imperial-X Kconfig name `TOUCHSCREEN_FTS_SPI` is retained; the optional
`aaabbb` touch-feature framework stays disabled.

The workflow starts from Imperial-X's existing `vendor/xiaomi/miatoll_defconfig`
and changes only touchscreen-related settings:

- enable `TOUCHSCREEN_COMMON` and `TOUCHSCREEN_FTS_SPI`;
- disable `TOUCHSCREEN_NT36xxx_HOSTDL_SPI` to avoid enabling the unrelated NVT
  driver alongside the Focaltech panel;
- leave optional AAABBB features disabled.

All other recovery kernel options remain from the Imperial-X defconfig. This
is intentionally a minimal *touchscreen fragment*, not a replacement minimal
kernel config that could remove storage, crypto, USB, or recovery dependencies.
