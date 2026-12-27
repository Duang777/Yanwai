#!/bin/bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
base=5a7a8c0675ad578fb339477a00bc818ba16a02ec
git archive "$base" Core Resources/Pinyin.tsv Keyboard/PinyinShortcuts.tsv Keyboard/Keypad.tsv Keyboard/Context.tsv Keyboard/Extended.tsv | tar -x -C "$work"
mkdir -p "$work/Tools"
cp Tools/{SentenceSamples,EverydaySamples,TransferSamples,LongFormSamples,ReplaySamples,CompactSamples,CompactReplay,VocabularySamples,CompactCheck,CompactEveryday}.tsv "$work/Tools/"
swiftc -O "$work"/Core/*.swift Tools/BenchmarkContext.swift Tools/SentenceBenchmark.swift -o "$work/old"
swiftc -O Core/*.swift Tools/BenchmarkContext.swift Tools/SentenceBenchmark.swift -o "$work/current"
for samples in Tools/{SentenceSamples,EverydaySamples,TransferSamples,LongFormSamples,ReplaySamples,CompactSamples,CompactReplay,VocabularySamples,CompactCheck,CompactEveryday}.tsv; do
  echo "0.18.0 $samples"
  (cd "$work" && ./old "$samples")
  echo "current $samples"
  "$work/current" "$samples"
done

swiftc -O "$work"/Core/*.swift Tools/BenchmarkContext.swift Tools/RepairBenchmark.swift -o "$work/mistakes-old"
swiftc -O Core/*.swift Tools/BenchmarkContext.swift Tools/RepairBenchmark.swift -o "$work/mistakes-current"
echo "0.18.0 single-edit cases"
(cd "$work" && ./mistakes-old)
echo "current single-edit cases"
"$work/mistakes-current"
