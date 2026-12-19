#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GITHUB_REPOSITORY:?Missing repository}"
: "${GITHUB_SHA:?Missing commit SHA}"
version=$(sed -nE 's/^static NSString \*const RPVersion = @"([0-9]+\.[0-9]+\.[0-9]+)";$/\1/p' Sources/ReplyProbe.m)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Invalid plugin version' >&2; exit 1; }
release_flags=()
case "${1:---private}" in
  --private)
    expected_visibility=private
    tag="v$version"
    label=Private
    notes='私有分发：动态库含内置 API Key，禁止公开转发或将此仓库转为公开。源码附件不含密钥。'
    ;;
  --public-test)
    expected_visibility=public
    tag="v$version-test"
    label='Public Test'
    notes='公开测试版：动态库内的测试 Key 可被提取，只用于测试。源码附件不含密钥。'
    release_flags=(--prerelease)
    ;;
  *) echo 'Usage: bash Scripts/publish_release.sh [--private|--public-test]' >&2; exit 2 ;;
esac
existing_tag=$(gh api "repos/$GITHUB_REPOSITORY/git/matching-refs/tags/$tag" --jq ".[] | select(.ref == \"refs/tags/$tag\") | .ref")
[[ -z "$existing_tag" ]] || { echo "Tag already exists: $tag" >&2; exit 1; }

bash Scripts/export_source.sh
archive="XQReplyProbe-$version-source.zip"
cp dist/XQReplyProbe-source-preview.zip "dist/$archive"
(cd dist && shasum -c SHA256.txt && shasum -a 256 XQReplyProbe.dylib "$archive" > RELEASE-SHA256.txt)

visibility=$(gh api "repos/$GITHUB_REPOSITORY" --jq .visibility)
[[ "$visibility" == "$expected_visibility" ]] || { echo "Release mode requires a $expected_visibility repository" >&2; exit 1; }
gh release create "$tag" "dist/$archive" dist/XQReplyProbe.dylib dist/RELEASE-SHA256.txt \
  --repo "$GITHUB_REPOSITORY" --target "$GITHUB_SHA" --title "XQReplyProbe $version ($label)" \
  ${release_flags[@]+"${release_flags[@]}"} --notes "$notes"
