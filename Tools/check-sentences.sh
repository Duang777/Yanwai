#!/bin/bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
base=a1e6484a88702ae99c04a04d39eac01db86a96f7
git archive "$base" Core Resources/Pinyin.tsv Keyboard/PinyinShortcuts.tsv Keyboard/Keypad.tsv Keyboard/Context.tsv Keyboard/Extended.tsv | tar -x -C "$work"
mkdir -p "$work/Tools" "$work/current-core"
cp Core/*.swift "$work/current-core/"
cp Tools/{BenchmarkContext,SentenceBenchmark,RepairBenchmark}.swift "$work/Tools/"
normal=(Tools/{SentenceSamples,EverydaySamples,TransferSamples,LongFormSamples,ReplaySamples,VocabularySamples}.tsv)
compact=(Tools/{CompactSamples,CompactReplay,CompactCheck,CompactEveryday,CompactFresh,CompactExtra,CompactTransfer}.tsv)
cp "${normal[@]}" "${compact[@]}" Tools/LetterBlends.tsv "$work/Tools/"
swiftc -O "$work"/Core/*.swift "$work"/Tools/BenchmarkContext.swift "$work"/Tools/SentenceBenchmark.swift -o "$work/old"
swiftc -O "$work"/current-core/*.swift "$work"/Tools/BenchmarkContext.swift "$work"/Tools/SentenceBenchmark.swift -o "$work/current"
for samples in "${normal[@]}" "${compact[@]}"; do
  echo "0.21.0 $samples"
  (cd "$work" && ./old "$samples")
  echo "current $samples"
  "$work/current" "$samples"
done

compare_letters() {
  echo "0.21.0 automatic letters $1"
  (cd "$work" && ./old --letters "$@")
  echo "current automatic letters $1"
  "$work/current" --letters "$@"
}
compare_letters "${compact[@]}"
compare_letters Tools/LetterBlends.tsv

echo "0.21.0 sentence endings"
(cd "$work" && ./old --predictions "${compact[@]}")
echo "current sentence endings"
"$work/current" --predictions "${compact[@]}"

swiftc -O "$work"/Core/*.swift "$work"/Tools/BenchmarkContext.swift "$work"/Tools/RepairBenchmark.swift -o "$work/mistakes-old"
swiftc -O "$work"/current-core/*.swift "$work"/Tools/BenchmarkContext.swift "$work"/Tools/RepairBenchmark.swift -o "$work/mistakes-current"
echo "0.21.0 single-edit cases"
(cd "$work" && ./mistakes-old)
echo "current single-edit cases"
"$work/mistakes-current"
