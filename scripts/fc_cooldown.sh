#!/usr/bin/env bash
set -euo pipefail

# fc_cooldown.sh — Manage posting cooldown by topic
# Prevents rapid-fire posting on similar topics
# Returns 0 if NOT in cooldown (safe to post)
# Returns 1 if in cooldown (skip posting)

# Configuration
COOLDOWN_DIR="${FC_COOLDOWN_DIR:-/tmp/fc_cooldown}"
COOLDOWN_MINUTES="${FC_COOLDOWN_MINUTES:-10}"  # Default: 10 min cooldown
MAX_AGE_MINUTES="${FC_COOLDOWN_MAX_AGE:-60}"  # Clean entries older than 1 hour

# Create cooldown directory if it doesn't exist
mkdir -p "$COOLDOWN_DIR"

usage() {
  echo "Usage: fc_cooldown.sh <action> [topic]"
  echo ""
  echo "Actions:"
  echo "  check <topic>    Check if topic is in cooldown"
  echo "  set <topic>      Mark topic as posted (starts cooldown)"
  echo "  clean             Clean old cooldown entries"
  echo ""
  echo "Environment variables:"
  echo "  FC_COOLDOWN_DIR         Cooldown file directory (default: /tmp/fc_cooldown)"
  echo "  FC_COOLDOWN_MINUTES      Cooldown time in minutes (default: 10)"
  echo "  FC_COOLDOWN_MAX_AGE      Clean entries older than N minutes (default: 60)"
  exit 1
}

if [[ $# -eq 0 ]] || [[ "$1" == "-h" ]] || [[ "$1" == "--help" ]]; then
  usage
fi

# Generate topic hash (first 8 chars of MD5)
topic_hash() {
  echo -n "$1" | md5sum | cut -c1-8
}

# Clean old entries
clean_old() {
  local current_ms=$(date +%s)000
  local cutoff_sec=$(($(date +%s) - MAX_AGE_MINUTES * 60))
  local cutoff_ms=$((cutoff_sec * 1000))

  find "$COOLDOWN_DIR" -name "*.json" -type f 2>/dev/null | while read -r file; do
    local file_time=$(stat -c %Y "$file" 2>/dev/null || echo "0")
    local file_ms=$((file_time * 1000))

    if [[ "$file_ms" -lt "$cutoff_ms" ]]; then
      rm -f "$file" 2>/dev/null || true
    fi
  done
}

ACTION="$1"
TOPIC="${2:-}"

case "$ACTION" in
  check)
    if [[ -z "$TOPIC" ]]; then
      echo '{"error":"Topic required for check action"}' >&2
      exit 2
    fi

    HASH=$(topic_hash "$TOPIC")
    COOLDOWN_FILE="$COOLDOWN_DIR/$HASH.json"

    # Clean old entries first
    clean_old

    # Check if cooldown file exists
    if [[ ! -f "$COOLDOWN_FILE" ]]; then
      echo "not_in_cooldown"
      exit 0
    fi

    # Read cooldown file
    POST_TIME=$(cat "$COOLDOWN_FILE" | jq -r '.post_time // 0')
    CURRENT_MS=$(date +%s)000
    COOLDOWN_MS=$((COOLDOWN_MINUTES * 60 * 1000))
    MIN_POST_TIME=$((POST_TIME + COOLDOWN_MS))

    if [[ "$CURRENT_MS" -lt "$MIN_POST_TIME" ]]; then
      # Still in cooldown
      REMAINING_MS=$((MIN_POST_TIME - CURRENT_MS))
      REMAINING_SEC=$((REMAINING_MS / 1000))
      echo "in_cooldown"
      echo "{\"error\":\"Topic in cooldown\",\"remaining_seconds\":$REMAINING_SEC,\"cooldown_minutes\":$COOLDOWN_MINUTES}" >&2
      exit 1
    else
      # Cooldown expired
      rm -f "$COOLDOWN_FILE"
      echo "not_in_cooldown"
      exit 0
    fi
    ;;

  set)
    if [[ -z "$TOPIC" ]]; then
      echo '{"error":"Topic required for set action"}' >&2
      exit 2
    fi

    # Clean old entries first
    clean_old

    HASH=$(topic_hash "$TOPIC")
    COOLDOWN_FILE="$COOLDOWN_DIR/$HASH.json"
    CURRENT_MS=$(date +%s)000

    # Create cooldown file
    jq -n --arg t "$TOPIC" --argjson p "$CURRENT_MS" \
      '{topic: $t, post_time: $p}' > "$COOLDOWN_FILE"

    echo "cooldown_set"
    exit 0
    ;;

  clean)
    clean_old
    echo "cleaned"
    exit 0
    ;;

  *)
    echo '{"error":"Unknown action: '"$ACTION"'"}' >&2
    usage
    ;;
esac
