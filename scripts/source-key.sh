#!/usr/bin/env bash
# Fingerprint of everything that goes into the images. It only changes when a
# watched upstream folder or this repository's own build files change.
# Usage: source-key.sh <sources.txt> <watch.txt>
# Prints the key. SOURCE_KEY_DETAILS=<file> also saves what it was made from.
set -euo pipefail
SOURCES="$1"; WATCH="$2"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
[ -s "$WATCH" ] || { echo "::error::Empty watch list" >&2; exit 1; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

for repo in $(cut -d' ' -f1 "$WATCH" | sort -u); do
    sha="$(sed -nE "s#^(src-git )?$repo (.*\^)?([0-9a-f]{40})\$#\3#p" "$SOURCES")"
    [ -n "$sha" ] || { echo "::error::No commit for $repo in $SOURCES" >&2; exit 1; }
    git init -q --bare "$TMP/$repo"
    git -C "$TMP/$repo" remote add origin "https://github.com/openwrt/$repo.git"
    # Folder listings only, no file contents
    for try in 1 2 3; do
        git -C "$TMP/$repo" fetch -q --depth 1 --filter=blob:none origin "$sha" && break
        [ "$try" = 3 ] && { echo "::error::Cannot fetch $repo" >&2; exit 1; }
        sleep 10
    done
    { grep "^$repo " "$WATCH" || true; } | while read -r _ path; do
        spec="$sha:$path"; [ "$path" = . ] && spec="$sha^{tree}"
        echo "$repo $path $(git -C "$TMP/$repo" rev-parse -q --verify "$spec" || echo missing)"
    done >> "$TMP/details"
done
# Scripts that only write the release page do not change the images
PAGE="^scripts/(publish-nightly|notify-release|security-notes|changelog)\.sh$"
(cd "$HERE" && git ls-files variants patches scripts build.sh .github/workflows/nightly.yml | grep -vE "$PAGE" | sort | xargs sha256sum) >> "$TMP/details"
if [ -n "${SOURCE_KEY_DETAILS:-}" ]; then cp "$TMP/details" "$SOURCE_KEY_DETAILS"; fi
sha256sum < "$TMP/details" | cut -c1-64
