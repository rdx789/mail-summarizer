#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
# Mail Summarizer (skills variant) — wrapper script
# LLM_BACKEND values match the local-llm-backend skill's naming:
# "ollama", "openai_compatible" (not "llama_server"), "omlx" or "mlx_lm".
# ─────────────────────────────────────────────────────────────────────────────

MAIL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHON="$MAIL_DIR/.venv/bin/python"
MIN_GAP=3600    # minimum seconds between runs (1 hour); prevents double-fire on quick restarts
LOG_FILE="$HOME/Library/Logs/mail-summarizer-skills.log"
GAP_FILE="$HOME/.mail_summarizer_skills_last_run"

# ── Load LLM_BACKEND and its config from .env — single source of truth with main.py ──
set -a
# shellcheck disable=SC1091
source "$MAIL_DIR/.env"
set +a
if [ "$LLM_BACKEND" != "ollama" ] && [ "$LLM_BACKEND" != "openai_compatible" ] && [ "$LLM_BACKEND" != "omlx" ] && [ "$LLM_BACKEND" != "mlx_lm" ]; then
    echo "ERROR: LLM_BACKEND='$LLM_BACKEND' in $MAIL_DIR/.env must be 'ollama', 'openai_compatible', 'omlx', or 'mlx_lm' — aborting."
    exit 1
fi
if [ "$LLM_BACKEND" = "ollama" ] && { [ -z "$OLLAMA_URL" ] || [ -z "$OLLAMA_MODEL" ]; }; then
    echo "ERROR: OLLAMA_URL / OLLAMA_MODEL not set in $MAIL_DIR/.env — aborting."
    exit 1
fi
if [ "$LLM_BACKEND" = "openai_compatible" ] && [ -z "$LLAMA_MODEL_PATH" ]; then
    echo "ERROR: LLAMA_MODEL_PATH not set in $MAIL_DIR/.env — aborting."
    exit 1
fi
if [ "$LLM_BACKEND" = "omlx" ] && { [ -z "$OMLX_BASE_URL" ] || [ -z "$OMLX_MODEL" ] || [ -z "$OMLX_API_KEY" ]; }; then
    echo "ERROR: OMLX_BASE_URL / OMLX_MODEL / OMLX_API_KEY not set in $MAIL_DIR/.env — aborting."
    exit 1
fi
if [ "$LLM_BACKEND" = "mlx_lm" ] && [ -z "$MLX_MODEL" ]; then
    echo "ERROR: MLX_MODEL not set in $MAIL_DIR/.env — aborting."
    exit 1
fi
LLAMA_SERVER_BIN="${LLAMA_SERVER_BIN:-/opt/homebrew/bin/llama-server}"
LLAMA_PORT=8080
OMLX_BIN="${OMLX_BIN:-$HOME/.omlx/bin/omlx}"

# POST to an oMLX model endpoint ("load" or "unload"). The key goes through -K
# rather than the command line, where `ps` would show it. 300s: loading reads
# 20+ GB from disk.
omlx_model() {
    curl -sS --fail-with-body --max-time 300 -X POST \
        -K <(printf 'header = "Authorization: Bearer %s"\n' "$OMLX_API_KEY") \
        "$OMLX_BASE_URL/models/$OMLX_MODEL/$1"
}

# ── Redirect all output to log file ──────────────────────────────────────────
exec >> "$LOG_FILE" 2>&1
echo ""
echo "═══════════════════════════════════════════════════"
echo "  Mail Summarizer (skills)  $(date '+%Y-%m-%d %H:%M:%S')"
echo "═══════════════════════════════════════════════════"

# ── Single-instance lock — a run can outlast MIN_GAP, so the gap check alone
#    doesn't prevent two runs (and two in-memory models) overlapping ───────────
LOCK_DIR="$HOME/.mail_summarizer_skills.lock"
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    OLD_PID=$(cat "$LOCK_DIR/pid" 2>/dev/null)
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        echo "Another run (PID $OLD_PID) is still in progress — skipping."
        exit 0
    fi
    echo "Removing stale lock (PID ${OLD_PID:-unknown})."
    rm -rf "$LOCK_DIR"
    mkdir "$LOCK_DIR" || exit 1
fi
echo $$ > "$LOCK_DIR/pid"
trap 'rm -rf "$LOCK_DIR"' EXIT

# ── Minimum gap check ─────────────────────────────────────────────────────────
NOW=$(date +%s)
if [ -f "$GAP_FILE" ]; then
    LAST=$(cat "$GAP_FILE")
    ELAPSED=$(( NOW - LAST ))
    if (( ELAPSED < MIN_GAP )); then
        echo "Last run was ${ELAPSED}s ago (min gap ${MIN_GAP}s) — skipping."
        exit 0
    fi
fi
echo "$NOW" > "$GAP_FILE"

LLAMA_STARTED_BY_US=false

if [ "$LLM_BACKEND" = "ollama" ]; then
    # ── Load the Ollama model into memory before the run ──────────────────────
    echo "Loading $OLLAMA_MODEL into Ollama..."
    if ! curl -sf "$OLLAMA_URL" \
            -d "{\"model\":\"$OLLAMA_MODEL\",\"prompt\":\"\",\"keep_alive\":\"30m\"}" \
            -o /dev/null; then
        echo "ERROR: could not reach Ollama at $OLLAMA_URL — aborting."
        exit 1
    fi
    echo "  → $OLLAMA_MODEL loaded."
elif [ "$LLM_BACKEND" = "omlx" ]; then
    # ── Start oMLX if needed, then load the model before the run ──────────────
    if ! curl -sf --max-time 10 "${OMLX_BASE_URL%/v1}/health" -o /dev/null; then
        echo "Starting oMLX..."
        if ! "$OMLX_BIN" start --timeout 120; then
            echo "ERROR: could not start oMLX with $OMLX_BIN — aborting."
            exit 1
        fi
    fi
    echo "Loading $OMLX_MODEL into oMLX..."
    if ! omlx_model load; then
        echo ""
        echo "ERROR: oMLX could not load $OMLX_MODEL (check OMLX_API_KEY, the model name and free memory) — aborting."
        exit 1
    fi
    echo ""
    echo "  → $OMLX_MODEL loaded."
elif [ "$LLM_BACKEND" = "mlx_lm" ]; then
    # ── No server to manage — mlx_lm loads the model in-process inside main.py ──
    echo "LLM_BACKEND=mlx_lm — model loads in-process, nothing to start."
else
    # ── Start llama-server if not already running ──────────────────────────────
    if curl -sf "http://localhost:$LLAMA_PORT/health" | grep -q '"status":"ok"'; then
        echo "llama-server already responding on :$LLAMA_PORT — reusing."
    else
        echo "Starting llama-server..."
        # No --parallel flag: leave it at llama-server's default (4 slots).
        # All 4 slots share one --ctx-size pool, so it must hold 4 articles
        # plus their summaries: 16384 overflowed ("Context size has been
        # exceeded") and failed all 4. 5 slots measured slower wall-clock than 4
        # on this hardware (memory-bandwidth contention) — don't add
        # --parallel 5 back without re-benchmarking.
        # The last three flags keep Qwen 4's ~20B lookup table on disk, which
        # is what lets it fit in 32 GB. Needs llama.cpp >= 1.2.0.
        "$LLAMA_SERVER_BIN" \
            --model "$LLAMA_MODEL_PATH" \
            --port  "$LLAMA_PORT" \
            --ctx-size 32768 \
            --n-gpu-layers 99 \
            --load-mode mmap \
            --lazy-mode on \
            -ot per_layer_token_embd=CPU \
            &
        LLAMA_PID=$!
        LLAMA_STARTED_BY_US=true

        echo "Waiting for llama-server to be ready..."
        READY=false
        for i in $(seq 1 120); do
            if curl -sf "http://localhost:$LLAMA_PORT/health" | grep -q '"status":"ok"'; then
                echo "  → ready after ${i}s."
                READY=true
                break
            fi
            sleep 1
        done

        if ! $READY; then
            echo "ERROR: llama-server did not become ready in 120s — aborting."
            kill "$LLAMA_PID" 2>/dev/null
            exit 1
        fi
    fi
fi

# ── Run main.py ───────────────────────────────────────────────────────────────
echo "Running main.py..."
cd "$MAIL_DIR" || exit 1
"$PYTHON" -u main.py   # -u: unbuffered, so the log shows progress live
EXIT_CODE=$?
echo "main.py finished (exit $EXIT_CODE)."

if [ "$LLM_BACKEND" = "ollama" ]; then
    # ── Unload the model from Ollama so it frees GPU/RAM between runs ─────────
    echo "Unloading $OLLAMA_MODEL from Ollama..."
    curl -sf "$OLLAMA_URL" \
        -d "{\"model\":\"$OLLAMA_MODEL\",\"prompt\":\"\",\"keep_alive\":0}" \
        -o /dev/null
    echo "  → $OLLAMA_MODEL unloaded."
elif [ "$LLM_BACKEND" = "omlx" ]; then
    # ── Unload the model so it frees GPU/RAM between runs; oMLX keeps running ──
    echo "Unloading $OMLX_MODEL from oMLX..."
    omlx_model unload || echo "WARNING: could not unload $OMLX_MODEL — unload it in the oMLX app."
    echo ""
elif $LLAMA_STARTED_BY_US; then
    # ── Stop llama-server if we started it ─────────────────────────────────────
    echo "Shutting down llama-server (PID $LLAMA_PID)..."
    kill "$LLAMA_PID" 2>/dev/null
    wait "$LLAMA_PID" 2>/dev/null
    echo "llama-server stopped."
fi

# Success stamp read by check_alive.sh (the watchdog) — only written when main.py exited 0.
[ "$EXIT_CODE" -eq 0 ] && date +%s > "$HOME/.mail_summarizer_skills_last_ok"

echo "Done  $(date '+%Y-%m-%d %H:%M:%S')"
exit $EXIT_CODE
