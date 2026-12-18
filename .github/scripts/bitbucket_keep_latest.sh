#!/bin/bash
# Delete every Bitbucket Downloads file that is not of the newest GitHub release (user
# 2026-12-18: "delete all previous bitbucket downloads. keep latest only. including rc and
# production release").
# Env: GH_TOKEN, GH_REPO, BB_USER, BB_TOKEN, BB_REPO. Optional KEEP_TAG (default: the newest
# GitHub release). A file is kept when its name has "-<tag>-" (so rc4 does not keep rc40).
set -euo pipefail
if [ -z "${BB_TOKEN:-}" ]; then
  echo "::warning::Secret BITBUCKET_TOKEN is not set: no Bitbucket clean-up."; exit 0
fi
# The newest release by creation time (the API list is not in date order). Drafts count, so
# the release job of a new tag sees its own draft as the newest.
LIST=$RUNNER_TEMP/gh_releases.json; : > "$LIST"
for p in 1 2 3 4 5; do
  gh api "repos/$GH_REPO/releases?per_page=100&page=$p" > "$RUNNER_TEMP/gh_page.json"
  [ "$(jq length "$RUNNER_TEMP/gh_page.json")" = 0 ] && break
  jq -c '.[] | {tag_name, created_at}' "$RUNNER_TEMP/gh_page.json" >> "$LIST"
done
NEWEST=$(jq -rs 'sort_by(.created_at) | last | .tag_name' "$LIST")
KEEP=${KEEP_TAG:-$NEWEST}
if [ "$KEEP" != "$NEWEST" ]; then
  echo "$KEEP is not the newest release ($NEWEST): no clean-up."; exit 0
fi
CFG=$RUNNER_TEMP/bbc.curl
trap 'rm -f "$CFG"' EXIT
if [ -n "${BB_USER:-}" ]; then printf 'user = "%s:%s"\n' "$BB_USER" "$BB_TOKEN" > "$CFG"
else printf 'header = "Authorization: Bearer %s"\n' "$BB_TOKEN" > "$CFG"; fi
URL="https://api.bitbucket.org/2.0/repositories/$BB_REPO/downloads"
# All file names (100 a page).
NAMES=$RUNNER_TEMP/bb_names.txt; : > "$NAMES"
NEXT="$URL?pagelen=100"
while [ -n "$NEXT" ] && [ "$NEXT" != null ]; do
  code=$(curl -sS -K "$CFG" -o "$RUNNER_TEMP/bb_list.json" -w '%{http_code}' "$NEXT") || code=000
  if [ "$code" != 200 ]; then
    echo "::error::Bitbucket list failed: HTTP $code $(head -c 300 "$RUNNER_TEMP/bb_list.json")"; exit 1
  fi
  jq -r '.values[].name' "$RUNNER_TEMP/bb_list.json" >> "$NAMES"
  NEXT=$(jq -r '.next // empty' "$RUNNER_TEMP/bb_list.json")
done
echo "Keep the files of $KEEP. Files on Bitbucket: $(wc -l < "$NAMES")"
KEPT=0; DELETED=0; FAILED=0
while IFS= read -r n; do
  [ -z "$n" ] && continue
  if [[ "$n" == *"-$KEEP-"* ]]; then echo "KEEP   $n"; KEPT=$((KEPT+1)); continue; fi
  enc=$(jq -rn --arg s "$n" '$s|@uri')
  code=$(curl -sS -K "$CFG" -o "$RUNNER_TEMP/bb_del.out" -w '%{http_code}' -X DELETE "$URL/$enc") || code=000
  if [ "$code" = 204 ] || [ "$code" = 200 ] || [ "$code" = 404 ]; then
    echo "DELETE $n"; DELETED=$((DELETED+1))
  else
    echo "::error::Delete $n: HTTP $code $(head -c 300 "$RUNNER_TEMP/bb_del.out")"; FAILED=1
    if [ "$code" = 401 ] || [ "$code" = 403 ]; then
      echo "::error::Bitbucket refused the delete. BITBUCKET_TOKEN needs the delete scope for repositories (delete:repository:bitbucket) as well as write:repository:bitbucket."
      exit 1
    fi
  fi
done < "$NAMES"
echo "Kept $KEPT, deleted $DELETED."
exit $FAILED
