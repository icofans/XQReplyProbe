#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/xqreply-tests.XXXXXX")
trap 'rm -f "$tmp"/*; rmdir "$tmp"' EXIT
compiler=(xcrun --sdk macosx clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation)
for test in Composer ControllerGraph Message Session Feature JevClient Voice; do
  sources=("Tests/${test}Tests.m")
  case "$test" in
    Voice) sources+=(Sources/RPVoice.m) ;;
    Feature) sources+=(-framework NaturalLanguage Sources/RPFeatures.m) ;;
    JevClient) sources+=(-framework NaturalLanguage Sources/RPFeatures.m Sources/RPJevClient.m) ;;
  esac
  "${compiler[@]}" "${sources[@]}" -o "$tmp/$test"
  "$tmp/$test"
done
