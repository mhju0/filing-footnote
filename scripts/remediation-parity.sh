#!/usr/bin/env bash
set -euo pipefail
run=$1
shift
sources=ios/FootnoteKit/Sources/FootnoteKit
mkdir -p "$run/original"
git archive 350b95d4e0bce603fc1d098aa50513abe98de170 "$sources" | tar -xf - -C "$run/original"
cp scripts/remediation-parity.swift "$run/main.swift"
for version in original current; do
  dir=$sources
  if [[ $version == original ]]; then dir="$run/original/$sources"; fi
  swiftc -O -whole-module-optimization "$dir"/*.swift "$run/main.swift" -o "$run/parity"
  "$run/parity" "$@" > "$run/$version.txt"
done
cmp "$run/original.txt" "$run/current.txt"
