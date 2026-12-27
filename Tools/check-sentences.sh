#!/bin/bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
base=a1a529ee779acbb5d8dbeb8e5b4db5fd886c7f68
git archive "$base" Core Resources/Pinyin.tsv Keyboard/PinyinShortcuts.tsv Keyboard/Keypad.tsv Keyboard/Context.tsv Keyboard/Extended.tsv | tar -x -C "$work"
mkdir -p "$work/Tools" "$work/current-core"
cp Core/*.swift "$work/current-core/"
cp Tools/{BenchmarkContext,SentenceBenchmark,RepairBenchmark}.swift "$work/Tools/"
normal=(Tools/{SentenceSamples,EverydaySamples,TransferSamples,LongFormSamples,ReplaySamples,VocabularySamples}.tsv)
compact=(Tools/{CompactSamples,CompactReplay,CompactCheck,CompactEveryday,CompactFresh,CompactExtra,CompactTransfer}.tsv)
contact=(Tools/{CompactFollowUp,CompactContactReplay}.tsv)
timeSamples=(Tools/{CompactTimeQuestions,CompactTimeReplay,CompactAppointmentPairs,CompactWeather,CompactWeatherReplay,CompactArrival,CompactArrivalReplay}.tsv)
cp "${normal[@]}" "${compact[@]}" "${contact[@]}" "${timeSamples[@]}" Tools/LetterBlends.tsv "$work/Tools/"
swiftc -O "$work"/Core/*.swift "$work"/Tools/BenchmarkContext.swift "$work"/Tools/SentenceBenchmark.swift -o "$work/old"
swiftc -O "$work"/current-core/*.swift "$work"/Tools/BenchmarkContext.swift "$work"/Tools/SentenceBenchmark.swift -o "$work/current"
for samples in "${normal[@]}" "${compact[@]}" "${contact[@]}" "${timeSamples[@]}"; do
  echo "0.22.0 $samples"
  (cd "$work" && ./old "$samples")
  echo "current $samples"
  "$work/current" "$samples"
done

compare_letters() {
  echo "0.22.0 automatic letters $1"
  (cd "$work" && ./old --letters "$@")
  echo "current automatic letters $1"
  "$work/current" --letters "$@"
}
compare_letters "${compact[@]}"
compare_letters Tools/LetterBlends.tsv

echo "0.22.0 sentence endings"
(cd "$work" && ./old --predictions "${compact[@]}")
echo "current sentence endings"
"$work/current" --predictions "${compact[@]}"

swiftc -O "$work"/Core/*.swift "$work"/Tools/BenchmarkContext.swift "$work"/Tools/RepairBenchmark.swift -o "$work/mistakes-old"
swiftc -O "$work"/current-core/*.swift "$work"/Tools/BenchmarkContext.swift "$work"/Tools/RepairBenchmark.swift -o "$work/mistakes-current"
echo "0.22.0 single-edit cases"
(cd "$work" && ./mistakes-old)
echo "current single-edit cases"
"$work/mistakes-current"
echo "0.22.0 two-edit cases"
(cd "$work" && ./mistakes-old --double)
echo "current two-edit cases"
"$work/mistakes-current" --double
echo "0.22.0 two-edit replay"
(cd "$work" && ./mistakes-old --double --replay)
echo "current two-edit replay"
"$work/mistakes-current" --double --replay
