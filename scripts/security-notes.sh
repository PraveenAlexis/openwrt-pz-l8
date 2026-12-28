#!/usr/bin/env bash
# List security-related commits between two nightlies that touch installed components.
# Usage: security-notes.sh <old-sources.txt> <new-sources.txt> [ap|router]   (needs gh)
# Prints markdown. Exit 0 = fixes found, 1 = none found, 2 = could not check.
set -uo pipefail
WORDS='CVE-[0-9]{4}-[0-9]+|GHSA-|security|vulnerab|overflow|out-of-bounds|use-after-free|injection|XSS|traversal'
# Components in the AP image; everything else is not installed on it.
PARTS='hostapd|wpa|wifi-scripts|mac80211|ath11k|kernel|generic|qualcommax|uhttpd|ustream-ssl|mbedtls|dropbear|netifd|procd|ubus|ubox|libubox|rpcd|uci|ucode|jsonfilter|busybox|base-files|fstools|apk|ca-certificates|libiwinfo|iwinfo|iw|usteer|zlib|musl|toolchain|cgi-io|luci-base|luci-mod-[a-z]+|luci-app-(package-manager|usteer|wifihistory|statistics)|collectd|rrdtool1|luci-theme-(bootstrap|footstrap)'
# Extra components that only the router image has
[ "${3:-ap}" = router ] && PARTS="$PARTS|dnsmasq|odhcpd|odhcp6c|firewall4|nftables|libnftnl|ppp|uclient|luci|luci-app-firewall|luci-proto-[a-z0-9]+"
FOUND=1
sha() { sed -nE "s#^(src-git )?$2 (.*\^)?([0-9a-f]{40})\$#\3#p" "$1"; }
for r in openwrt luci packages; do
    a=$(sha "$1" $r); b=$(sha "$2" $r)
    [ -n "$a" ] && [ -n "$b" ] || exit 2
    [ "$a" = "$b" ] && continue
    list=$(gh api --paginate "repos/openwrt/$r/compare/$a...$b?per_page=100" \
        --jq '.commits[] | [.sha[0:7], .html_url, (.commit.message | split("\n")[0]), (.commit.message | gsub("[\n\t]"; " "))] | @tsv') || exit 2
    while IFS=$'\t' read -r s url title msg; do
        [ -n "$s" ] || continue
        grep -qE "^($PARTS)(:|,| )" <<<"$title" || continue
        if grep -qiE "$WORDS" <<<"$msg" || grep -qE '^kernel: bump' <<<"$title"; then
            echo "- $title ([$s]($url))"; FOUND=0
        fi
    done <<<"$list"
done
exit $FOUND
