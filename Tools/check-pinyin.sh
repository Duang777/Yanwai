#!/bin/bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Compare against the first published algorithm using the same current lexicon.
git show 7911aaf:Core/Pinyin.swift > "$work/Baseline.swift"
sed -e 's/Pinyin/ReferencePinyin/g' -e 's/Candidate/ReferenceCandidate/g' \
  "$work/Baseline.swift" > "$work/Reference.swift"
swiftc -O Core/Pinyin.swift "$work/Reference.swift" Tools/Compare.swift -o "$work/compare"
"$work/compare"

swiftc -O "$work/Baseline.swift" Tools/Benchmark.swift -o "$work/baseline"
swiftc -O Core/Pinyin.swift Tools/Benchmark.swift -o "$work/current"
swiftc -O -D ASSIST Core/Pinyin.swift Core/PinyinAssist.swift Tools/Benchmark.swift -o "$work/assist"
for version in baseline current assist; do
  echo "$version"
  for iteration in 1 2 3; do
    /usr/bin/time -l "$work/$version" 2>&1 | grep -E 'queries|parse_ms|peak memory footprint'
  done
done
