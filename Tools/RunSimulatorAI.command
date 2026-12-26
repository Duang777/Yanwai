#!/bin/bash
# Apple Silicon Mac, iOS Simulator Debug builds. No listener on the LAN.
set -euo pipefail
cd "$(dirname "$0")/.."
cache="$PWD/.build/simulator-ai"
model="$cache/HY-MT1.5-1.8B-Q4_K_M.gguf"
mkdir -p "$cache"
if [[ -x "$cache/llama-b13718/llama-server" ]]; then
  server="$cache/llama-b13718/llama-server"
elif command -v llama-server >/dev/null; then
  server="$(command -v llama-server)"
elif [[ -x /opt/homebrew/bin/llama-server ]]; then
  server=/opt/homebrew/bin/llama-server
else
  echo 'Install llama.cpp first, for example with brew install llama.cpp.'
  exit 1
fi
if [[ ! -f "$model" ]]; then
  echo 'Downloading HY-MT 1.5 (1.13 GB). See docs/AI.md for the model license.'
  curl -fLsS --retry 2 https://modelscope.cn/models/Tencent-Hunyuan/HY-MT1.5-1.8B-GGUF/resolve/master/HY-MT1.5-1.8B-Q4_K_M.gguf -o "$model.part"
  mv "$model.part" "$model"
fi
echo "4383ac0c3c8e476de98ff979c2a3f069f8c4fb385e7860cf2d28da896cc477c7  $model" | shasum -a 256 -c -
echo "Starting translation on 127.0.0.1:18735. Press Control-C to stop."
exec "$server" -m "$model" --alias hy-mt-local --host 127.0.0.1 --port 18735 --ctx-size 2048 --parallel 1 --no-webui --log-disable
