#!/bin/sh
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
source_file="$repo_root/flutter_inappwebview_forge_ios/ios/flutter_inappwebview_forge_ios/Sources/flutter_inappwebview_forge_ios/WebViewLifecycleCoordinator.swift"
test_file="$repo_root/flutter_inappwebview_forge_ios/ios/flutter_inappwebview_forge_ios/Tests/WebViewLifecycleCoordinatorTests.swift"
output_file=$(mktemp "${TMPDIR:-/tmp}/forge-ios-lifecycle.XXXXXX")
module_cache=$(mktemp -d "${TMPDIR:-/tmp}/forge-ios-lifecycle-cache.XXXXXX")
trap 'rm -f "$output_file"; rm -rf "$module_cache"' EXIT

swiftc -DDEBUG -parse-as-library -module-cache-path "$module_cache" "$source_file" "$test_file" -o "$output_file"
"$output_file"

ios_package="$repo_root/flutter_inappwebview_forge_ios/ios/flutter_inappwebview_forge_ios"
ios_sources="$ios_package/Sources/flutter_inappwebview_forge_ios"

swiftc -DDEBUG -parse-as-library -module-cache-path "$module_cache" \
  "$ios_sources/Types/MethodChannelResult.swift" \
  "$ios_sources/Types/CallbackResult.swift" \
  "$ios_sources/Types/BaseCallbackResult.swift" \
  "$ios_package/Tests/CallbackResultTests.swift" -o "$output_file"
"$output_file"

# The defaultBehaviour getter captures self weakly, so calling it from deinit
# does nothing and WebKit's completion handler is never called.
if grep -A 2 'deinit {' "$ios_sources/InAppWebView/WebViewChannelDelegate.swift" | grep -q 'defaultBehaviour(nil)'; then
  echo "WebViewChannelDelegate.swift: call completeDefaultBehaviour(nil) in deinit, not defaultBehaviour(nil)" >&2
  exit 1
fi
