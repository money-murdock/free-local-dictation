#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo 'This setup supports Apple Silicon Macs only.' >&2
    exit 1
fi
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swift >/dev/null; then
    echo 'Install Apple command-line tools with: xcode-select --install' >&2
    exit 1
fi
if ! command -v brew >/dev/null; then
    echo 'Install Homebrew from https://brew.sh, reopen Terminal, and rerun this script.' >&2
    exit 1
fi
if ! command -v ollama >/dev/null; then
    echo 'Install the Ollama Mac app from https://ollama.com/download/mac, open it, and rerun this script.' >&2
    exit 1
fi
if [[ ! -x /opt/homebrew/bin/whisper-cli ]]; then
    brew install whisper.cpp
fi
if ! curl -fsS --max-time 3 http://127.0.0.1:11434/api/version >/dev/null; then
    open -a Ollama
    ready=false
    for _ in {1..30}; do
        if curl -fsS --max-time 2 http://127.0.0.1:11434/api/version >/dev/null 2>&1; then
            ready=true
            break
        fi
        sleep 1
    done
    if [[ "$ready" != true ]]; then
        echo 'Open Ollama, finish its initial setup, and rerun this script.' >&2
        exit 1
    fi
fi
if ! ollama show qwen2.5:7b >/dev/null 2>&1; then
    ollama pull qwen2.5:7b
fi

mkdir -p models
model='models/ggml-small.en.bin'
expected='c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d'
verify_model() {
    [[ -f "$model" ]] && printf '%s  %s\n' "$expected" "$model" | shasum -a 256 -c - >/dev/null 2>&1
}
if ! verify_model; then
    partial=$(mktemp models/whisper-download.XXXXXX)
    trap 'rm -f "$partial"' EXIT
    curl -fL --retry 3 https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en.bin -o "$partial"
    printf '%s  %s\n' "$expected" "$partial" | shasum -a 256 -c -
    mv "$partial" "$model"
    trap - EXIT
fi
bash scripts/build.sh
echo 'Setup complete. Run: bash scripts/install.sh'
