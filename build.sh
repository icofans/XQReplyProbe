#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
mode=${1:---public}
case "$mode" in
  --public)
    unset QINIU_API_KEY ANTDIGITAL_API_KEY RP_REQUIRE_BUILTIN RP_REQUIRE_QINIU RP_REQUIRE_ANTDIGITAL RP_BUILTIN_CONFIG_FILE
    output=dist/public
    ;;
  --private)
    output=dist
    export RP_REQUIRE_BUILTIN=1
    ;;
  *) printf 'Usage: bash build.sh [--public|--private]\n' >&2; exit 2 ;;
esac
if [[ "$mode" == --private && -n "${RP_BUILTIN_CONFIG_FILE:-}" ]]; then
  set +x
  source "$RP_BUILTIN_CONFIG_FILE"
fi
mkdir -p "$output" dist/clang-module-cache
header_dir=$(mktemp -d "$output/config.XXXXXX")
trap 'rm -f "$header_dir/RPBuiltinConfig.h"; rmdir "$header_dir"' EXIT
python3 Scripts/build_config.py "$header_dir/RPBuiltinConfig.h"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
LIBRARY="$output/XQReplyProbe.dylib"
xcrun clang -isysroot "$SDK" -target arm64-apple-ios14.0 \
  -I "$header_dir" -dynamiclib -fobjc-arc -fmodules -fmodules-cache-path=dist/clang-module-cache -Wall -Wextra -Werror \
  -O2 -framework UIKit -framework Foundation -framework Security -framework Vision -framework ImageIO -framework NaturalLanguage \
  -install_name "@rpath/${LIBRARY##*/}" \
  Sources/ReplyProbe.m Sources/RPJevClient.m Sources/RPFeatures.m Sources/RPMedia.m Sources/RPVoice.m Sources/RPVoiceAuto.m Sources/RPReplyBar.m -o "$LIBRARY"
/usr/bin/codesign --force --sign - --timestamp=none "$LIBRARY"
/usr/bin/codesign --verify --strict "$LIBRARY"
/usr/bin/otool -L "$LIBRARY"
(cd "$output" && /usr/bin/shasum -a 256 XQReplyProbe.dylib > SHA256.txt)
