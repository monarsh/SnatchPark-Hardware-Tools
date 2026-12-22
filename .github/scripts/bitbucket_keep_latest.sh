#!/bin/bash
# Delete every Bitbucket Downloads file that is not of the kept GitHub releases: the 2 newest
# production releases and the newest rc (user 2026-12-22: "keep 3 latest versions. 2 from
# production and 1 from rc"). A tag with "-" is an rc.
# Env: GH_TOKEN, GH_REPO, BB_USER, BB_TOKEN, BB_REPO. Optional KEEP_TAG: the tag of the build;
# no clean-up when it is not kept. Optional KEEP_PRODUCTION (default 2), KEEP_RC (default 1).
# Optional RESTORE=1: files of a kept release that are missing on Bitbucket are uploaded again
# from its GitHub release (for example an older production deleted by the 2-version rule).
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
PROD=${KEEP_PRODUCTION:-2}
RC=${KEEP_RC:-1}
mapfile -t KEEP < <(jq -rs --argjson p "$PROD" --argjson r "$RC" '
  sort_by(.created_at) | reverse
  | ([.[] | select(.tag_name | contains("-") | not)][:$p] + [.[] | select(.tag_name | contains("-"))][:$r])
  | .[].tag_name' "$LIST")
if [ ${#KEEP[@]} = 0 ]; then echo "::error::No GitHub releases found."; exit 1; fi
if [ -n "${KEEP_TAG:-}" ] && [[ " ${KEEP[*]} " != *" $KEEP_TAG "* ]]; then
  echo "$KEEP_TAG is not kept ($PROD production + $RC rc: ${KEEP[*]}): no clean-up."; exit 0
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
if [ "${RESTORE:-}" = 1 ]; then
  RESTORED=0
  D=$RUNNER_TEMP/bb_restore; mkdir -p "$D"
  for t in "${KEEP[@]}"; do
    [ -n "${KEEP_TAG:-}" ] && [ "$t" = "$KEEP_TAG" ] && continue # uploaded by the build
    while IFS= read -r a; do
      [ -z "$a" ] && continue
      grep -qxF "$a" "$NAMES" && continue
      rm -f "$D"/*
      if ! gh release download "$t" --repo "$GH_REPO" -p "$a" -D "$D"; then
        echo "::error::Restore $a: GitHub download failed"; FAILED=1; continue
      fi
      code=$(curl -sS -K "$CFG" -o "$RUNNER_TEMP/bb_up.out" -w '%{http_code}' -X POST \
        -F "files=@$D/$a" "$URL") || code=000
      if [ "$code" = 201 ] || [ "$code" = 200 ]; then
        echo "UPLOAD $a ($t was missing on Bitbucket)"; RESTORED=$((RESTORED+1))
      else
        echo "::error::Restore $a: HTTP $code $(head -c 300 "$RUNNER_TEMP/bb_up.out")"; FAILED=1
      fi
    done < <(gh api "repos/$GH_REPO/releases/tags/$t" --jq '.assets[].name')
  done
  echo "Restored $RESTORED."
fi
exit $FAILED
