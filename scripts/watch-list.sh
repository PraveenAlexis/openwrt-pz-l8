#!/usr/bin/env bash
# List the upstream source folders that end up in an image, as "<repo> <path>".
# Usage: watch-list.sh <openwrt-dir> <manifest>   (after a build)
set -euo pipefail
OW="$(cd "$1" && pwd -P)"; MAN="$2"; INFO="$OW/tmp/.packageinfo"
[ -s "$INFO" ] || { echo "::error::$INFO not found" >&2; exit 1; }

# Shared by every package and by the kernel
printf 'openwrt %s\n' config include rules.mk toolchain package/Makefile \
    target/Makefile target/linux/Makefile target/linux/generic target/linux/qualcommax \
    package/kernel/linux
echo "luci luci.mk"

# Makefiles of the installed packages and of what they are built against
awk -v man="$MAN" '
    BEGIN { while ((getline l < man) > 0) { sub(/ - .*/, "", l); if (l != "") want[l] = 1 } }
    /^Source-Makefile: / { mk = $2; deps = ""; next }
    /^Build-Depends: /   { deps = substr($0, 16); bdeps[mk] = deps; next }
    /^Package: /         { pkg = $2; src[pkg] = mk; if (pkg in want) hit[pkg] = mk; next }
    /^ABI-Version: /     { if ((pkg $2) in want) hit[pkg $2] = src[pkg]; next }
    END {
        delete want["kernel"] # the kernel itself is not listed there; watched above
        for (p in want) {
            if (!(p in hit)) { print "UNKNOWN " p; continue }
            out[hit[p]] = 1
        }
        for (m in src) { d = src[m]; n = split(d, a, "/"); dir[a[n-1]] = d }
        for (m in out) todo[m] = 1
        for (m in todo) {
            n = split(bdeps[m], a, " ")
            for (i = 1; i <= n; i++) {
                x = a[i]; sub(/^.*:/, "", x); sub(/^\+/, "", x)
                if (x ~ /\/host$/) continue
                sub(/\/.*/, "", x)
                if (x in src) out[src[x]] = 1; else if (x in dir) out[dir[x]] = 1
            }
        }
        for (m in out) print "MK " m
    }' "$INFO" |
while read -r kind what; do
    if [ "$kind" = UNKNOWN ]; then
        # Never miss an update because a package could not be traced
        echo "::warning::Cannot trace package $what, watching all sources" >&2
        printf '%s .\n' openwrt packages luci routing telephony video
        continue
    fi
    # Feed packages are symlinks into feeds/<repo>/
    dir="$(cd "$OW/$(dirname "$what")" && pwd -P)"; dir="${dir#"$OW"/}"
    case "$dir" in
        feeds/*/*) dir="${dir#feeds/}"; echo "${dir%%/*} ${dir#*/}" ;;
        *)         echo "openwrt $dir" ;;
    esac
done | sort -u
