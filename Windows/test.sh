#!/bin/bash
# Build the portable DLL sources and link a memory-only C++ client on macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sources=()
while IFS= read -r name; do sources+=("Core/$name.swift"); done < Windows/CoreSources.txt
swiftc -swift-version 6 -parse-as-library -warnings-as-errors -emit-library -module-name YanwaiEngine \
  "${sources[@]}" Windows/Engine.swift -o "$out/libYanwaiEngine.dylib"
cp Resources/Pinyin.tsv Keyboard/{Context,Extended}.tsv "$out/"
clang++ -std=c++17 -Wall -Wextra -Werror -pedantic Windows/Tests/Memory.cpp \
  -L"$out" -lYanwaiEngine -Wl,-rpath,"$out" -o "$out/Memory"
(cd "$out" && ./Memory)
