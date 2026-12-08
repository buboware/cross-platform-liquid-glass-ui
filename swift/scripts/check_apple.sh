#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This gate requires macOS with Xcode/Command Line Tools; it cannot validate Metal or AppKit on Linux." >&2
  exit 2
fi
mkdir -p .build/native-validation
xcrun --sdk macosx metal -c Sources/PrismGlass/Resources/prism.metal -o .build/native-validation/prism.air
swift build -c release
swift test
if [[ "${1:-}" == "--smoke" ]]; then
  binary_path="$(swift build -c release --show-bin-path)"
  "$binary_path/PrismDemo" --smoke --snapshot-dir .build/native-validation
fi
