#!/bin/bash
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git archive 58188a148c15b201d9bf9fc41f7938d741eb27cf Core Resources/Pinyin.tsv Keyboard/PinyinShortcuts.tsv Keyboard/Keypad.tsv | tar -x -C "$work"
mkdir -p "$work/Tools"
cp Tools/SentenceSamples.tsv "$work/Tools/"
swiftc -O -D OLD_ENGINE "$work"/Core/*.swift Tools/SentenceBenchmark.swift -o "$work/old"
swiftc -O Core/*.swift Tools/SentenceBenchmark.swift -o "$work/current"
echo "0.10.0"
(cd "$work" && ./old)
echo "current"
"$work/current"
