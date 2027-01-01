#!/usr/bin/env bash
# List the commits between two releases that touch something in the images.
# Usage: changelog.sh <old-sources.txt> <new-sources.txt> <watch.txt> [<watch-ap.txt>]   (needs gh)
# With <watch-ap.txt>, commits that only affect the router image are marked.
# OWN_REPO, OWN_OLD and OWN_NEW also list changes to this repository's build files.
# SECURITY_WORDS and SECURITY_TITLES (used by security-notes.sh) keep only matching commits.
# Prints markdown. Exit 0 = listed or nothing changed, 1 = no match, 2 = could not check.
set -uo pipefail
OLD="$1"; NEW="$2"; WATCH="$3"; AP="${4:-}"
MAX=100
[ -s "$WATCH" ] || exit 2
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
sha() { sed -nE "s#^(src-git )?$2 (.*\^)?([0-9a-f]{40})\$#\3#p" "$1"; }
paths() { grep "^$2 " "$1" | cut -d' ' -f2-; }
# Keep GitHub from turning names and numbers in commit titles into links or HTML
clean() { sed -E 's/&/\&amp;/g; s/</\&lt;/g; s/([@#])/\1<!-- -->/g; s/([][*_`|\\])/\\\1/g'; }

# Keep commits whose text matches SECURITY_WORDS or whose title matches SECURITY_TITLES
only_security() {
    grep -iE -e "$SECURITY_WORDS" -e "^[0-9a-f]+	($SECURITY_TITLES)"
}

section() { # title owner/repo old new file-with-paths [file-with-ap-paths]
    local title="$1" repo="$2" a="$3" b="$4" n total dir="$TMP/git-${2//\//-}" try
    [ "$a" = "$b" ] && return 0
    n=$(gh api "repos/$repo/compare/$a...$b?per_page=1" --jq .ahead_by) || return 2
    [ "$n" -gt 0 ] || return 0
    git init -q --bare "$dir" || return 2
    # Commits and folder listings only, no file contents
    for try in 1 2 3; do
        git -C "$dir" fetch -q --depth $((n + 1)) --filter=blob:none "https://github.com/$repo.git" "$a" "$b" && break
        [ "$try" = 3 ] && return 2
        sleep 5
    done
    local all ap=
    mapfile -t all < "$5"
    [ ${#all[@]} -gt 0 ] || return 0
    git -C "$dir" log --no-merges --no-renames --format='%H%x09%s%x09%B%x00' "$a..$b" -- "${all[@]}" > "$TMP/raw" || return 2
    tr '\n' ' ' < "$TMP/raw" | tr '\0' '\n' | sed 's/^ //; /^$/d' > "$TMP/full"
    if [ -n "${SECURITY_WORDS:-}" ]; then
        only_security < "$TMP/full" > "$TMP/match"; [ $? -le 1 ] || return 2 # 1 = no match
        mv "$TMP/match" "$TMP/full"
    fi
    cut -f1,2 "$TMP/full" > "$TMP/log"
    [ -s "$TMP/log" ] || return 0
    if [ -n "${6:-}" ]; then
        mapfile -t ap < "$6"
        : > "$TMP/ap"
        [ -s "$6" ] && { git -C "$dir" log --no-merges --no-renames --format=%H "$a..$b" -- "${ap[@]}" > "$TMP/ap" || return 2; }
    fi
    total=$(wc -l < "$TMP/log")
    [ -n "${SECURITY_WORDS:-}" ] || { echo; echo "**$title**"; echo; }
    head -n "$MAX" "$TMP/log" | while IFS=$'\t' read -r h s; do
        note=
        if [ -n "${6:-}" ] && ! grep -q "$h" "$TMP/ap"; then note=" *(router only)*"; fi
        echo "- $(clean <<<"$s") ([${h:0:7}](https://github.com/$repo/commit/$h))$note"
    done
    [ "$total" -le "$MAX" ] || echo "- ...and $((total - MAX)) more: [full list](https://github.com/$repo/compare/$a...$b)"
}

declare -A NAMES=([openwrt]="OpenWrt" [luci]="Web interface (LuCI)" [packages]="Packages" [routing]="Routing packages" [telephony]="Telephony packages" [video]="Video packages")
for r in openwrt luci packages routing telephony video; do
    paths "$WATCH" $r > "$TMP/all"
    [ -s "$TMP/all" ] || continue
    a=$(sha "$OLD" $r); b=$(sha "$NEW" $r)
    [ -n "$a" ] && [ -n "$b" ] || exit 2
    set --
    if [ -n "$AP" ]; then paths "$AP" $r > "$TMP/only-ap"; set -- "$TMP/only-ap"; fi
    section "${NAMES[$r]}" "openwrt/$r" "$a" "$b" "$TMP/all" "$@" >> "$TMP/out" || exit 2
done
if [ -n "${OWN_REPO:-}" ] && [ -n "${OWN_OLD:-}" ] && [ -n "${OWN_NEW:-}" ]; then
    printf '%s\n' variants patches scripts build.sh .github/workflows/nightly.yml ':!scripts/publish-nightly.sh' \
        ':!scripts/notify-release.sh' ':!scripts/security-notes.sh' ':!scripts/changelog.sh' > "$TMP/all"
    section "Build setup (this project)" "$OWN_REPO" "$OWN_OLD" "$OWN_NEW" "$TMP/all" >> "$TMP/out" || exit 2
fi
if [ -s "$TMP/out" ]; then cat "$TMP/out"; exit 0; fi
[ -z "${SECURITY_WORDS:-}" ] || exit 1
echo "No changes that affect the images."
