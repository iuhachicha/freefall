#!/bin/sh
# First-time setup fetches dependencies and model weights. The installed app
# starts its own network-restricted inference processes after setup.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SUPPORT="$HOME/Library/Application Support/Freefall Local"
CACHE="${FREEFALL_LOCAL_CACHE:-$ROOT/app/build/local-assets}"
APP="${FREEFALL_LOCAL_APPLICATIONS:-/Applications}/Freefall Local.app"
RUNTIME="$SUPPORT/runtime"
MODELS="$SUPPORT/models"
PY="$SUPPORT/brain/bin/python"
PORT=11439
OLLAMA_VERSION=0.40.22
OLLAMA_SHA=52d17a0e4611b998c30aab437361a93503e0a9d0c9dc89e8f7eec21794aaa042
MODEL=gemma4:e2b-it-q4_K_M

if [ "$(uname -s)" != Darwin ] || [ "$(uname -m)" != arm64 ]; then
    echo "Freefall Local requires an Apple silicon Mac." >&2
    exit 1
fi
if ! command -v uv >/dev/null 2>&1; then
    echo "Install uv first: https://docs.astral.sh/uv/getting-started/installation/" >&2
    exit 1
fi
mkdir -p "$CACHE" "$SUPPORT" "$MODELS/ollama" "$MODELS/voice" "$(dirname "$APP")"

if [ ! -x "$PY" ]; then
    uv venv --python '>=3.12,<3.14' "$SUPPORT/brain"
fi
uv pip install --python "$PY" "$ROOT[local-stt]"
"$PY" - "$PY" "$SUPPORT/brain.json" <<'PYTHON'
import json
from pathlib import Path
import sys

target = Path(sys.argv[2])
temp = target.with_suffix(".tmp")
temp.write_text(json.dumps({"python": sys.argv[1]}), encoding="utf-8")
temp.replace(target)
PYTHON

"$ROOT/app/scripts/bundle.sh" --local
ditto "$ROOT/app/build/Freefall Local.app" "$APP"
codesign --verify --strict "$APP"
echo "Installed $APP"

if [ ! -x "$RUNTIME/ollama" ] || [ "$(cat "$RUNTIME/version" 2>/dev/null || true)" != "$OLLAMA_VERSION" ]; then
    archive="$CACHE/ollama-darwin.tgz"
    if [ ! -f "$archive" ]; then
        curl --fail --location --retry 4 \
            --output "$archive.partial" \
            "https://github.com/ollama/ollama/releases/download/v$OLLAMA_VERSION/ollama-darwin.tgz"
        mv "$archive.partial" "$archive"
    fi
    printf '%s  %s\n' "$OLLAMA_SHA" "$archive" | shasum -a 256 -c -
    mkdir -p "$RUNTIME"
    tar -xzf "$archive" -C "$RUNTIME"
    test -x "$RUNTIME/ollama"
    printf '%s\n' "$OLLAMA_VERSION" > "$RUNTIME/version"
fi

if [ ! -f "$MODELS/ollama/manifests/registry.ollama.ai/library/gemma4/${MODEL#*:}" ]; then
    if nc -z 127.0.0.1 "$PORT"; then
        echo "Quit Freefall Local before installing its Gemma model (port $PORT is already in use)." >&2
        exit 1
    fi
    export OLLAMA_HOST="127.0.0.1:$PORT" OLLAMA_MODELS="$MODELS/ollama" OLLAMA_NO_CLOUD=1
    "$RUNTIME/ollama" serve > "$CACHE/ollama-setup.log" 2>&1 &
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
    trap 'exit 1' HUP INT TERM
    attempts=0
    until nc -z 127.0.0.1 "$PORT"; do
        attempts=$((attempts + 1))
        if [ "$attempts" -ge 60 ] || ! kill -0 "$pid" 2>/dev/null; then
            echo "Ollama did not start. See $CACHE/ollama-setup.log." >&2
            exit 1
        fi
        sleep 1
    done
    "$RUNTIME/ollama" pull "$MODEL"
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    trap - EXIT HUP INT TERM
fi
if ! FREEFALL_MODELS_DIR="$MODELS/voice" "$PY" -m freefall.cli speech-model status | grep -x 'parakeet:v3 ready' >/dev/null; then
    FREEFALL_MODELS_DIR="$MODELS/voice" "$PY" -m freefall.cli speech-model install parakeet:v3
fi
echo "Gemma and Parakeet are ready. Open Freefall Local from Applications."
