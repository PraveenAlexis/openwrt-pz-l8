#!/usr/bin/env bash
# Refuse to publish an image that lacks what a PZ-L8 needs to boot and serve Wi-Fi.
# Usage: verify-image.sh <openwrt-dir> <artifact-dir> <ap|router>
set -uo pipefail
OW="$1"; ART="$2"; VARIANT="${3:-}"; FAIL=0
ok()  { echo "ok    $1"; }
bad() { echo "::error::$1"; FAIL=1; }
check() { local msg="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$msg"; else bad "MISSING: $msg"; fi; }
sha_is() { [ "$(sha256sum "$1" 2>/dev/null | cut -d' ' -f1)" = "$2" ]; }
one() { local f; for f in "$@"; do [ -e "$f" ] && { echo "$f"; return; }; done; echo /nonexistent; }

COMMON="kmod-ath11k-smallbuffers kmod-ath11k-ahb ath11k-firmware-ipq5018-qcn6122
        luci-mod-admin-full uhttpd libustream-mbedtls px5g-mbedtls dropbear netifd"
case "$VARIANT" in
    ap)     NEED="$COMMON wpad-mesh-mbedtls usteer luci-app-usteer luci-app-package-manager luci-theme-footstrap luci-app-wifihistory luci-app-statistics collectd-mod-iwinfo" ;;
    router) NEED="$COMMON wpad-basic-mbedtls luci dnsmasq odhcpd-ipv6only odhcp6c firewall4 luci-app-firewall ppp ppp-mod-pppoe" ;;
    *)      bad "Unknown variant '$VARIANT', expected ap or router"; exit 1 ;;
esac
echo "=== checking $VARIANT image ==="

VMLINUX=$(one "$OW"/build_dir/target-aarch64*/linux-qualcommax_ipq50xx/linux-*/vmlinux)
ROOT=$(one "$OW"/build_dir/target-aarch64*/root-qualcommax)
IMG=$(one "$ART"/*sysupgrade*.bin)
MAN=$(one "$ART"/*.manifest)

# V2 units brick without this flash driver
check "FM25LS01 (V2) flash driver in kernel" grep -aq FM25LS01 "$VMLINUX"
check "F50D1G41LB (V1) flash driver in kernel" grep -aq F50D1G41LB "$VMLINUX"

FW="$ROOT/lib/firmware/ath11k"
check "2.4 GHz calibration data" sha_is "$FW/IPQ5018/hw1.0/board-2.bin" 0e9f2cd9fafbd3acde3422b20a3df87c4ad51ca113789a92ab6075651bc46155
check "5 GHz calibration data" sha_is "$FW/QCN6122/hw1.0/board-2.bin" 40e1d6fff8844d22a0d471dff4fe24144a709e40eac485e7fc55f8279c304b75
check "MAC address handling for PZ-L8" grep -q 'cmcc,pz-l8' "$ROOT/etc/hotplug.d/firmware/11-ath11k-caldata"

for p in $NEED; do
    # Library names can carry an ABI number, such as libfoo21
    check "package $p" grep -qE "^$p[0-9]* - " "$MAN"
done

AP_SETUP="$ROOT/etc/uci-defaults/99-init-ap"
if [ "$VARIANT" = ap ]; then
    check "AP first-boot setup" test -s "$AP_SETUP"
    # An access point must not hand out addresses on the main router's network.
    # Match variants too, such as odhcpd-ipv6only and dnsmasq-full.
    for p in dnsmasq odhcpd firewall4; do
        if grep -qE "^$p(-[^ ]+)? - " "$MAN"; then bad "UNEXPECTED package $p in AP image"; else ok "no $p"; fi
    done
else
    # This script would bridge the WAN port into the LAN, behind no firewall
    if [ -e "$AP_SETUP" ]; then bad "UNEXPECTED AP first-boot setup in router image"; else ok "no AP first-boot setup"; fi
fi

LIST=$(tar -tf "$IMG" 2>/dev/null)
for m in CONTROL kernel root; do
    if grep -qx "sysupgrade-cmcc_pz-l8/$m" <<<"$LIST"; then ok "sysupgrade contains $m"; else bad "MISSING: sysupgrade $m"; fi
done
[ "$FAIL" = 0 ] && echo "=== $VARIANT image checks passed ===" || echo "=== $VARIANT image checks FAILED ==="
exit "$FAIL"
