#!/bin/bash
# Delete every Bitbucket Downloads file that is not of the 2 newest GitHub releases, rc or
# production (user 2026-12-18: "delete all previous bitbucket downloads. keep 2 latest versions
# only. including rc and production release").
# Env: GH_TOKEN, GH_REPO, BB_USER, BB_TOKEN, BB_REPO. Optional KEEP_TAG: the tag of the build;
# no clean-up when it is not one of the 2 newest releases. Optional KEEP_COUNT (default 2).
# A file is kept when its name is <package>-<tag>-<platform>: "-<tag>-" and the rest does not
# start with "rc<digit>" (so rc4 does not keep rc40, and v1.1.0 does not keep v1.1.0-rc49).
# Drafts do not count (the stm32cubeprog-* drafts), except the draft of KEEP_TAG.
set -euo pipefail
if [ -z "${BB_TOKEN:-}" ]; then
  echo "::warning::Secret BITBUCKET_TOKEN is not set: no Bitbucket clean-up."; exit 0
fi
# The newest releases by creation time (the API list is not in date order). Only "v" tags.
# The draft of KEEP_TAG counts, so the release job of a new tag sees its own draft.
LIST=$RUNNER_TEMP/gh_releases.json; : > "$LIST"
for p in 1 2 3 4 5; do
  gh api "repos/$GH_REPO/releases?per_page=100&page=$p" > "$RUNNER_TEMP/gh_page.json"
  [ "$(jq length "$RUNNER_TEMP/gh_page.json")" = 0 ] && break
  jq -c --arg k "${KEEP_TAG:-}" '.[] | select((.tag_name | startswith("v")) and ((.draft | not) or .tag_name == $k))
    | {tag_name, created_at}' "$RUNNER_TEMP/gh_page.json" >> "$LIST"
done
COUNT=${KEEP_COUNT:-2}
mapfile -t KEEP < <(jq -rs --argjson n "$COUNT" 'sort_by(.created_at) | reverse | .[:$n][] | .tag_name' "$LIST")
if [ ${#KEEP[@]} = 0 ]; then echo "::error::No GitHub releases found."; exit 1; fi
if [ -n "${KEEP_TAG:-}" ] && [[ " ${KEEP[*]} " != *" $KEEP_TAG "* ]]; then
  echo "$KEEP_TAG is not one of the $COUNT newest releases (${KEEP[*]}): no clean-up."; exit 0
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
echo "Keep the files of ${KEEP[*]}. Files on Bitbucket: $(wc -l < "$NAMES")"
KEPT=0; DELETED=0; FAILED=0
while IFS= read -r n; do
  [ -z "$n" ] && continue
  keep=0
  for t in "${KEEP[@]}"; do
    if [[ "$n" == *"-$t-"* ]]; then rest=${n#*-"$t"-}; [[ "$rest" =~ ^rc[0-9] ]] || keep=1; fi
  done
  if [ $keep = 1 ]; then echo "KEEP   $n"; KEPT=$((KEPT+1)); continue; fi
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
