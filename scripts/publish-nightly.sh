#!/usr/bin/env bash
# Publish the images that passed verification as one release, marked Latest.
# Usage: publish-nightly.sh <downloads-dir> <tag> <commit>   (needs gh)
# <downloads-dir> holds firmware-ap/ and, if that build passed, firmware-router/.
# DRY_RUN=1 writes release/ and notes.md without publishing.
set -euo pipefail
IN="$1"; TAG="$2"; COMMIT="$3"
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -f "$IN/firmware-ap/openwrt-pz-l8-sysupgrade-ap.bin" ] || { echo "::error::No verified AP image, nothing published"; exit 1; }
ROUTER=false
[ -f "$IN/firmware-router/openwrt-pz-l8-sysupgrade-router.bin" ] && ROUTER=true

mkdir release
for v in ap router; do
    [ -d "$IN/firmware-$v" ] || continue
    (cd "$IN/firmware-$v" && sha256sum -c "sha256sums-$v")
    cat "$IN/firmware-$v/sha256sums-$v" >> release/sha256sums
    find "$IN/firmware-$v" -type f ! -name 'sha256sums-*' ! -name 'watch-*' -exec cp {} release/ \;
done
# The next check compares upstream with this key. Without a real key it builds
# again, so a missing router image is retried.
cat "$IN"/firmware-*/watch-*.txt | sort -u > release/watch.txt
KEY=incomplete
if $ROUTER; then KEY="$(SOURCE_KEY_DETAILS=release/build-inputs.txt bash "$HERE/source-key.sh" release/sources.txt release/watch.txt)" || KEY=incomplete; fi
echo "$KEY" > release/build-key.txt

VER=$(cat release/version.txt)
OLD=$(gh release list --limit 50 --json tagName,createdAt \
    --jq '[.[] | select(.tagName | startswith("nightly-"))] | sort_by(.createdAt) | last | .tagName // ""')
HAVE_OLD=false
[ -n "$OLD" ] && gh release download "$OLD" -p sources.txt -O old-sources.txt && HAVE_OLD=true

FIXES= UNCHECKED=false
security() { # variant
    if ! $HAVE_OLD; then echo "First release, nothing to compare with."; return; fi
    local rc=0 out
    out=$(bash "$HERE/security-notes.sh" old-sources.txt release/sources.txt "$IN/firmware-$1/watch-$1.txt") || rc=$?
    case $rc in
        0) echo "$out"; FIXES="$FIXES $1" ;;
        1) echo "None flagged since $OLD. This is an automatic check that can miss things, so see the change log too." ;;
        *) echo "Could not check for security fixes; review the changes by hand."; UNCHECKED=true ;;
    esac
}
changes() { # packages file
    $HAVE_OLD && gh release download "$OLD" -p "$1" -O "old-$1" 2>/dev/null || { echo "Nothing to compare with."; return; }
    echo '```diff'
    { diff -U0 "old-$1" "release/$1" || true; } | { grep -E '^[+-][^+-]' || echo none; } | head -200
    echo '```'
}

changelog() {
    if ! $HAVE_OLD; then echo "First release, nothing to compare with."; return; fi
    local repo="${GH_REPO:-}" old= ap=
    [ -z "$repo" ] || old=$(gh api "repos/$repo/commits/$OLD" --jq .sha) || old=
    if $ROUTER; then ap="$IN/firmware-ap/watch-ap.txt"; fi
    OWN_REPO="$repo" OWN_OLD="$old" OWN_NEW="$COMMIT" bash "$HERE/changelog.sh" \
        old-sources.txt release/sources.txt release/watch.txt ${ap:+"$ap"} ||
        echo "Could not list the changes this time; see the package changes below."
}

security ap > security-ap.md
if $ROUTER; then security router > security-router.md; fi
{
    echo "Firmware for CMCC PZ-L8, OpenWrt 25.12 ($VER)."
    echo
    echo "| Use the PZ-L8 as | File |"
    echo "|---|---|"
    echo "| **Access point** behind another router | \`openwrt-pz-l8-sysupgrade-ap.bin\` |"
    if $ROUTER; then
        echo "| **Main router** connected to the internet | \`openwrt-pz-l8-sysupgrade-router.bin\` |"
        echo
        echo "**Do not flash the router file on an access point.** It starts a DHCP server and firewall that can disrupt your network."
        echo "When switching between the two types, do not keep settings."
    else
        echo
        echo "The router image failed its build or checks this time, so it is not included."
    fi
    echo
    echo "**Automatic build, not tested on a router.** Back up your settings before flashing in LuCI: System > Backup / Flash Firmware."
    echo; echo "### Security: access point"; cat security-ap.md
    if $ROUTER; then echo; echo "### Security: router"; cat security-router.md; fi
    echo; echo "### Change log${OLD:+ since $OLD}"; changelog
    echo; echo "### Package changes: access point"; changes packages.txt
    if $ROUTER; then echo; echo "### Package changes: router"; changes packages-router.txt; fi
} > notes.md

case "$FIXES" in
    *ap*)     LABEL=" - SECURITY FIXES" ;;
    *router*) LABEL=" - ROUTER SECURITY FIXES" ;;
    *)        LABEL=; if $UNCHECKED; then LABEL=" - SECURITY NOT CHECKED"; fi ;;
esac
TITLE="Firmware $(date -u +%F) ($VER)$LABEL"
if [ -n "${DRY_RUN:-}" ]; then echo "DRY RUN: $TAG | $TITLE"; exit 0; fi
gh release create "$TAG" release/* --latest --title "$TITLE" --notes-file notes.md --target "$COMMIT"
