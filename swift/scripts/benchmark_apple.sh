#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This benchmark needs a Mac with Xcode/CLT, Metal, and a logged-in desktop; Apple timings cannot be measured on Linux." >&2
  exit 2
fi
if [[ "$#" -gt 2 ]]; then
  echo "Usage: scripts/benchmark_apple.sh [path/to/2.5/Swift] [output-directory]" >&2
  exit 2
fi
candidate_root="$PWD"
output_root="${2:-$candidate_root/.build/native-performance}"
mkdir -p "$output_root"
output_root="$(cd "$output_root" && pwd)"
export PRISM_METAL_PERF=1
export PRISM_BENCH_FRAMES="${PRISM_BENCH_FRAMES:-120}"
export PRISM_BENCH_VARIANT=candidate
export PRISM_BENCH_OUTPUT="$output_root/candidate"
xcrun --sdk macosx metal -c Sources/PrismGlass/Resources/prism.metal -o "$output_root/prism.air"
swift test -c release -Xswiftc -DPRISM_PERFORMANCE_26 --filter UniformPerformanceTests 2>&1 | tee "$output_root/uniform-tests.log"
swift test -c release -Xswiftc -DPRISM_PERFORMANCE_26 --filter MetalPerformanceTests 2>&1 | tee "$output_root/candidate.log"
if [[ "$#" -ge 1 ]]; then
  baseline_source="$(cd "$1" && pwd)"
  if [[ ! -f "$baseline_source/Package.swift" ]]; then
    echo "Baseline must be the Swift package directory from the accepted 2.5 release." >&2
    exit 2
  fi
  baseline_copy="$(mktemp -d "${TMPDIR:-/tmp}/prism-metal-baseline.XXXXXX")"
  trap 'rm -rf "$baseline_copy"' EXIT
  # Keep the user's baseline immutable. Only the common benchmark fixture is added to its temporary copy.
  python3 - "$baseline_source" "$baseline_copy" "$candidate_root" <<'PY'
from pathlib import Path
import json,shutil,sys
source,dest,candidate=map(Path,sys.argv[1:])
contract=json.loads((source/'Sources/PrismGlass/Resources/contract.json').read_text())
if contract.get('version')!='2.5.0':raise SystemExit('Expected the immutable accepted 2.5.0 baseline.')
for name in ['Dynamics.swift','Resources/prism.metal','Resources/materials.json','Resources/uniform_layout.json']:
    relative=Path('Sources/PrismGlass')/name
    if (source/relative).read_bytes()!=(candidate/relative).read_bytes():raise SystemExit(f'Accepted visual source differs: {name}')
shutil.copytree(source,dest,dirs_exist_ok=True,ignore=shutil.ignore_patterns('.build','.swiftpm'))
shutil.copy2(candidate/'Tests/PrismGlassTests/MetalPerformanceTests.swift',dest/'Tests/PrismGlassTests/MetalPerformanceTests.swift')
PY
  export PRISM_BENCH_VARIANT=baseline
  export PRISM_BENCH_OUTPUT="$output_root/baseline"
  (cd "$baseline_copy" && swift test -c release --filter MetalPerformanceTests.testRenderPerformance) 2>&1 | tee "$output_root/baseline.log"
  python3 "$candidate_root/scripts/compare_metal_benchmarks.py" "$output_root/baseline" "$output_root/candidate" "$output_root/comparison.json"
fi
printf 'Apple runtime measurements and optical snapshots: %s\n' "$output_root"
