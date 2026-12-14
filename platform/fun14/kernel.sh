[ -f "$SCRPATH/img/vendor_boot.img" ] || ERROR_EXIT "vendor_boot.img not found"
[ -f "$SCRPATH/img/vbmeta.img" ] || ERROR_EXIT "vbmeta.img not found"
[ -f "$SCRPATH/img/boot.img" ] || ERROR_EXIT "boot.img not found"
[ -f "$SCRPATH/img/dtbo.img" ] || ERROR_EXIT "dtbo.img not found"

mkdir -p "$DIROUT" && cp -f "$SCRPATH/img/vendor_boot.img" "$SCRPATH/img/boot.img" "$SCRPATH/img/vbmeta.img" "$SCRPATH/img/dtbo.img" "$DIROUT/"

# xhci-exynos.ko in vendor_boot dereferences NULL when the (USB 2.0 only) SoC enters host mode, which
# panics the phone as soon as any USB OTG device (e.g. USB-C earphones) is plugged in. Skip the faulty block.
python3 "$RECOREUI/tools/patch_xhci_exynos.py" "$DIROUT/vendor_boot.img" || \
    LOG_WARN "xhci-exynos host-mode patch NOT applied (see message above); USB OTG may kernel-panic"
