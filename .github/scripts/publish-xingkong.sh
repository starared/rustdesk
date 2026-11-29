#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob

package_dir=${1:?missing package directory}
tag=${TAG_NAME:?missing release tag}
version=${VERSION:?missing package version}
commit=$(git rev-parse 'HEAD^{commit}')
git check-ref-format "refs/tags/$tag"
[[ $tag != -* ]] || { echo "Invalid release tag: $tag" >&2; exit 1; }

apk=("$package_dir/xingkong-$version-aarch64"*.apk)
if (( ${#apk[@]} != 1 )); then
  echo "Expected one Android arm64 APK for $version" >&2
  exit 1
fi
files=("$package_dir/xingkong-$version-x86_64.exe" "$package_dir/xingkong-$version-x86_64.msi" "${apk[0]}")
for file in "${files[@]}"; do
  [[ -s "$file" ]] || { echo "Missing or empty: $file" >&2; exit 1; }
done

# An existing numbered tag is immutable. Only nightly follows a new build.
ref="refs/tags/$tag"
remote_ref=$(git ls-remote --refs origin "$ref")
old_oid=${remote_ref%%$'\t'*}
if [[ -n $old_oid ]]; then
  git fetch --quiet --no-tags origin "$ref"
  old_commit=$(git rev-parse 'FETCH_HEAD^{commit}')
  if [[ $tag != nightly && $old_commit != "$commit" ]]; then
    echo "$tag already refers to $old_commit, refusing to publish packages from $commit" >&2
    exit 1
  fi
fi

if gh release view "$tag" >/dev/null 2>&1; then
  gh release upload "$tag" "${files[@]}" --clobber
else
  gh release create "$tag" "${files[@]}" --target "$commit" --prerelease --title "$tag" --notes ""
fi
if [[ $tag == nightly && -n $old_oid && $old_commit != "$commit" ]]; then
  git push --force-with-lease="$ref:$old_oid" origin "$commit:$ref"
fi

# Keep release notes and unrelated attachments; remove only superseded client packages.
asset_names=$(gh release view "$tag" --json assets --jq '.assets[].name')
while IFS= read -r name; do
  case "$name" in
    xingkong-*.exe|xingkong-*.msi|xingkong-*.apk|rustdesk-*.exe|rustdesk-*.msi|rustdesk-*.apk)
      for file in "${files[@]}"; do
        [[ $name != "${file##*/}" ]] || continue 2
      done
      gh release delete-asset "$tag" "$name" --yes
      ;;
  esac
done <<< "$asset_names"
