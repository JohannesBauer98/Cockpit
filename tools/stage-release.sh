#!/usr/bin/env bash
set -euo pipefail

tag="$RELEASE_TAG"
if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo '::error::Use a vMAJOR.MINOR.PATCH version tag.'
  exit 1
fi

current_tag_object=$(gh api "repos/$GH_REPO/git/ref/tags/$tag" --jq .object.sha)
if [[ "$current_tag_object" != "$RELEASE_TAG_OBJECT" ]]; then
  echo '::error::The release tag moved after the build started.'
  exit 1
fi

files=("$RELEASE_DIR/Cockpit-${tag#v}-macOS-arm64.dmg" "$RELEASE_DIR/Cockpit-Quellcode.zip")
for file in "${files[@]}"; do
  test -s "$file"
done

marker="<!-- cockpit-release-tag-object: $RELEASE_TAG_OBJECT -->"
if release=$(gh release view "$tag" --json assets,body,isDraft); then
  if ! jq -e --arg marker "$marker" '(.body // "") | gsub("\r"; "") | split("\n") | index($marker)' <<< "$release" >/dev/null; then
    echo '::error::A release for this tag already exists without the matching tag provenance.'
    exit 1
  fi
  for file in "${files[@]}"; do
    if ! jq -e --arg name "${file##*/}" \
      'any(.assets[]; .name == $name and .state == "uploaded" and .size > 0)' <<< "$release" >/dev/null; then
      if ! jq -e '.isDraft' <<< "$release" >/dev/null; then
        echo "::error::The published release is missing a valid ${file##*/}."
        exit 1
      fi
      gh release upload "$tag" "$file" --clobber
    fi
  done
else
  release_notes=$(printf '%s\n\n%s\n' \
    'Test build for Apple Silicon on macOS 14 or later. The app uses an ad hoc signature. macOS may block the first launch after download.' \
    "$marker")
  gh release create "$tag" "${files[@]}" --verify-tag --target "$RELEASE_COMMIT" --draft --generate-notes \
    --title "Cockpit Portfolio ${tag#v}" \
    --notes "$release_notes"
fi
