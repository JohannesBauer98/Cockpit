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

source_name="Cockpit-Quellcode.zip"
source_archive="$RELEASE_DIR/$source_name"
test -s "$source_archive"

marker="<!-- cockpit-release-tag-object: $RELEASE_TAG_OBJECT -->"
if release=$(gh release view "$tag" --json assets,body,isDraft); then
  if ! jq -e --arg marker "$marker" '(.body // "") | gsub("\r"; "") | split("\n") | index($marker)' <<< "$release" >/dev/null; then
    echo '::error::A release for this tag already exists without the matching tag provenance.'
    exit 1
  fi
  if jq -e --arg name "$source_name" '.isDraft and any(.assets[]; .name != $name)' <<< "$release" >/dev/null; then
    echo '::error::The draft has assets other than the source archive. Remove them before staging a source-only release.'
    exit 1
  fi
  if ! jq -e --arg name "$source_name" \
    'any(.assets[]; .name == $name and .state == "uploaded" and .size > 0)' <<< "$release" >/dev/null; then
    if ! jq -e '.isDraft' <<< "$release" >/dev/null; then
      echo "::error::The published release is missing a valid $source_name."
      exit 1
    fi
    gh release upload "$tag" "$source_archive" --clobber
  fi
else
  release_notes=$(printf '%s\n\n%s\n' \
    'Install Cockpit Portfolio for Mac and iPhone through the [App Store](https://apps.apple.com/app/id6842915058).' \
    "$marker")
  gh release create "$tag" "$source_archive" --verify-tag --target "$RELEASE_COMMIT" --draft --generate-notes \
    --title "Cockpit Portfolio ${tag#v}" \
    --notes "$release_notes"
fi
