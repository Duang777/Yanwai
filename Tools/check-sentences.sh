#!/bin/bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
base=a99fcd538c1821ac0ccff7a08785527ae81754f2
git archive "$base" Core Resources/Pinyin.tsv Keyboard/PinyinShortcuts.tsv Keyboard/Keypad.tsv Keyboard/Context.tsv | tar -x -C "$work"
mkdir -p "$work/Tools"
cp Tools/{SentenceSamples,EverydaySamples,TransferSamples}.tsv "$work/Tools/"
swiftc -O "$work"/Core/*.swift Tools/SentenceBenchmark.swift -o "$work/old"
swiftc -O Core/*.swift Tools/SentenceBenchmark.swift -o "$work/current"
for samples in Tools/{SentenceSamples,EverydaySamples,TransferSamples}.tsv; do
  echo "0.13.0 $samples"
  (cd "$work" && ./old "$samples")
  echo "current $samples"
  "$work/current" "$samples"
done

swiftc -O "$work"/Core/*.swift Tools/RepairBenchmark.swift -o "$work/mistakes-old"
swiftc -O Core/*.swift Tools/RepairBenchmark.swift -o "$work/mistakes-current"
echo "0.13.0 single-edit cases"
(cd "$work" && ./mistakes-old)
echo "current single-edit cases"
"$work/mistakes-current"
