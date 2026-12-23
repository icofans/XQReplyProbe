#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
files=(.gitignore README.md build.sh builtin.env.example
  .github/workflows/ci.yml .github/workflows/private-build.yml .github/workflows/public-test-release.yml
  Scripts/build_config.py Scripts/test.sh Scripts/export_source.sh Scripts/publish_release.sh
  Sources/RPFeatures.{h,m} Sources/RPJevClient.{h,m} Sources/RPMedia.{h,m} Sources/RPVoice.{h,m} Sources/RPVoiceAuto.m
  Sources/RPReplyBar.{h,m} Sources/ReplyProbe.m
  Tests/{Composer,ControllerGraph,Feature,JevClient,Message,Session,Voice}Tests.m)
for path in "${files[@]}"; do
  [[ -f "$path" && ! -L "$path" ]] || { printf 'Invalid source file: %s\n' "$path" >&2; exit 1; }
done
mkdir -p dist
staging=$(mktemp -d dist/source-preview.XXXXXX)
trap 'rm -f "$staging/source.zip"; rmdir "$staging"' EXIT
zip -q -X "$staging/source.zip" "${files[@]}"
unzip -tq "$staging/source.zip"
mv -f "$staging/source.zip" dist/XQReplyProbe-source-preview.zip
printf '%s\n' dist/XQReplyProbe-source-preview.zip
