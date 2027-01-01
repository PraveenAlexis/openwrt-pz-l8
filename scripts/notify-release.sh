#!/usr/bin/env bash
# Tell the repository owner about a new release. The @mention in a commit
# comment makes GitHub notify them, and it works with Issues turned off.
# Usage: notify-release.sh <tag> <commit> <owner>   (needs gh and GH_REPO)
# DRY_RUN=1 prints the message without posting it.
set -euo pipefail
TAG="$1"; COMMIT="$2"; OWNER="$3"
TITLE="$(gh release view "$TAG" --json name --jq .name)"
URL="https://github.com/$GH_REPO/releases"
case "$TITLE" in
    *" - SECURITY FIXES")        SAY="**It has security fixes for the access point. Install it soon.**" ;;
    *" - ROUTER SECURITY FIXES") SAY="It has security fixes for the router image only." ;;
    *" - SECURITY NOT CHECKED")  SAY="**The security check could not run.** See the change log in the release notes." ;;
    *)                           SAY="No security fixes were flagged. See the release notes for what changed." ;;
esac
BODY="@$OWNER New firmware image: [$TITLE]($URL/tag/$TAG)

$SAY

For an access point, download [openwrt-pz-l8-sysupgrade-ap.bin]($URL/download/$TAG/openwrt-pz-l8-sysupgrade-ap.bin). Back up your settings first. Nothing is installed automatically."
if [ -n "${DRY_RUN:-}" ]; then echo "$BODY"; exit 0; fi
gh api "repos/$GH_REPO/commits/$COMMIT/comments" -f body="$BODY" --jq .html_url
