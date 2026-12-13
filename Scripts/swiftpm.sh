#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
command="$1"
shift
frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
args=()
if [[ -d "$frameworks/Testing.framework" && "$command" == test ]]; then
  args+=(-Xswiftc -F -Xswiftc "$frameworks" -Xlinker "-F$frameworks" -Xlinker -rpath -Xlinker "$frameworks")
fi
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
swift "$command" --build-system native --cache-path "$PWD/.build/cache" ${args[@]+"${args[@]}"} "$@"
