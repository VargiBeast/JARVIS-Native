#!/bin/bash
# Explicit user-invoked setup; does not send audio, credentials or personal data.
set -euo pipefail
if [[ "$(uname -s)" != Darwin ]]; then echo "Run this on your Mac."; exit 1; fi
if [[ ! -x /opt/homebrew/bin/whisper-cli && ! -x /usr/local/bin/whisper-cli ]]; then
  brew="$(command -v brew || true)"
  [[ -n "$brew" ]] || { echo "Install Homebrew first: https://brew.sh"; exit 1; }
  "$brew" install whisper-cpp
fi
directory="$HOME/.local/share/whisper"
mkdir -p "$directory"
target="$directory/ggml-base.bin"
expected="60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"
if [[ -f "$target" ]]; then
  actual="$(shasum -a 256 "$target" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]] || { echo "Existing model differs; not overwriting. Select a working model in JARVIS or move that file and rerun."; exit 1; }
else
  temporary="$(mktemp "$directory/.jarvis-model.XXXXXXXX")"
  trap 'rm -f "$temporary"' EXIT
  curl --fail --location --proto '=https' --proto-redir '=https' --retry 2 \
    'https://huggingface.co/ggerganov/whisper.cpp/resolve/fb5ed9369c26eaf08392504d8446da431e0fffb9/ggml-base.bin' -o "$temporary"
  actual="$(shasum -a 256 "$temporary" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]] || { echo "Model did not match the published SHA256; not installing."; exit 1; }
  # Do not replace an existing user file.
  [[ ! -e "$target" ]] || { echo "Model appeared during download; not overwriting."; exit 1; }
  mv -n "$temporary" "$target"
fi
printf 'Local multilingual Whisper model ready at %s\nReconnect JARVIS Phone calling.\n' "$target"
