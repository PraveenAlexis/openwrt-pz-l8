#!/usr/bin/env bash
# List commits between two releases that look like security fixes in one image.
# Usage: security-notes.sh <old-sources.txt> <new-sources.txt> <watch.txt>   (needs gh)
# <watch.txt> lists the upstream folders used by that image.
# This goes by the wording of each commit, so it can miss fixes or flag too much.
# Prints markdown. Exit 0 = fixes found, 1 = none found, 2 = could not check.
set -uo pipefail
WORDS='CVE-[0-9]{4}-[0-9]+|GHSA-|security|vulnerab|exploit|attack|malicious|hardening'
WORDS+='|overflow|out.of.bounds|use.after.free|double.free|memory corruption|null.pointer|uninitiali[sz]ed|denial.of.service'
WORDS+='|injection|inject (markup|html|script|command|code)|XSS|CSRF|traversal|innerHTML|unsaniti[sz]ed|fully sanitized'
WORDS+='|(auth[a-z]*|security|symlink|check|acl|path|restriction) bypass|privilege escalation|unauthori[sz]ed'
WORDS+='|predictable|/dev/urandom|information (leak|disclosure)'
# Only in the title: too common elsewhere
TITLES='kernel: bump|[^ ]+: .*\bescape '
SECURITY_WORDS="$WORDS" SECURITY_TITLES="$TITLES" OWN_REPO='' \
    exec bash "$(dirname "$0")/changelog.sh" "$1" "$2" "$3"
