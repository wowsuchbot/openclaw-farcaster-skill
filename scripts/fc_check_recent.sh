#!/usr/bin/env bash
set -euo pipefail

# fc_check_recent.sh — Check for duplicate/similar posts in recent history
# Returns 0 if NO similar post found (safe to post)
# Returns 1 if similar post found (skip posting)
# Returns 2 if error occurred

NEYNAR_BASE="https://api.neynar.com/v2/farcaster"
API_KEY="${NEYNAR_API_KEY:-}"
SIGNER_FID="${NEYNAR_SIGNER_FID:-}"  # FID of the bot/user posting

# Time window to check (in minutes)
TIME_WINDOW="${1:-5}"  # Default: 5 minutes
# Similarity threshold (0.0 to 1.0) - words that must overlap
SIMILARITY_THRESHOLD="${2:-0.6}"  # Default: 60% similarity

usage() {
  echo "Usage: fc_check_recent.sh [text_to_check] [time_window_minutes] [similarity_threshold]"
  echo ""
  echo "Checks recent casts from the bot for similar content."
  echo ""
  echo "Environment variables:"
  echo "  NEYNAR_API_KEY       Neynar API key"
  echo "  NEYNAR_SIGNER_FID    FID of the user/bot to check"
  echo ""
  echo "Parameters:"
  echo "  text_to_check         Text to compare against recent posts"
  echo "  time_window_minutes    How far back to check (default: 5)"
  echo "  similarity_threshold   Word overlap ratio 0-1 (default: 0.6)"
  exit 1
}

if [[ $# -eq 0 ]] || [[ "$1" == "-h" ]] || [[ "$1" == "--help" ]]; then
  usage
fi

TEXT_TO_CHECK="$1"

# Validation
if [[ -z "$API_KEY" ]]; then
  echo '{"error":"NEYNAR_API_KEY not set"}' >&2
  exit 2
fi

if [[ -z "$SIGNER_FID" ]]; then
  echo '{"error":"NEYNAR_SIGNER_FID not set"}' >&2
  exit 2
fi

# Calculate timestamp window
# Neynar uses milliseconds, so we need current time in ms
CURRENT_MS=$(date +%s)000
WINDOW_MS=$((TIME_WINDOW * 60 * 1000))
START_MS=$((CURRENT_MS - WINDOW_MS))

# Normalize text for comparison (lowercase, remove punctuation, collapse spaces)
normalize_text() {
  echo "$1" | tr '[:upper:]' '[:lower:]' | tr -d '[:punct:]' | tr -s ' ' ' | sed 's/^ *//;s/ *$//'
}

# Calculate word overlap similarity (Jaccard-like)
calculate_similarity() {
  local text1="$1"
  local text2="$2"

  # Get unique words from each text
  local words1=$(echo "$text1" | tr ' ' '\n' | sort -u)
  local words2=$(echo "$text2" | tr ' ' '\n' | sort -u)

  # Count words
  local count1=$(echo "$words1" | wc -l)
  local count2=$(echo "$words2" | wc -l)

  # Find intersection (words in both)
  local intersection=$(comm -12 <(echo "$words1") <(echo "$words2") | wc -l)

  # Count union (total unique words)
  local union=$(comm -23 <(echo "$words1") <(echo "$words2") <(echo "$words2") | wc -l)

  # Jaccard index: intersection / union
  if [[ "$union" -eq 0 ]]; then
    echo "0"
  else
    echo "scale=4; $intersection / $union" | bc
  fi
}

# Get recent casts from the bot
# Use cursor pagination to get enough history
RESPONSE=$(curl -sS "$NEYNAR_BASE/feed?fid=$SIGNER_FID&limit=30&apiKey=$API_KEY")

# Check for API errors
ERROR=$(echo "$RESPONSE" | jq -r '.error // empty')
if [[ -n "$ERROR" && "$ERROR" != "empty" ]]; then
  echo "{\"error\":\"$ERROR\"}" >&2
  exit 2
fi

# Extract casts and filter by time window
RECENT_CASTS=$(echo "$RESPONSE" | jq -r --argjson start "$START_MS" \
  '.casts[] | select(.timestamp > $start) | .text')

if [[ -z "$RECENT_CASTS" ]]; then
  # No recent casts, safe to post
  echo "safe"
  exit 0
fi

# Normalize the text to check
NORMALIZED_CHECK=$(normalize_text "$TEXT_TO_CHECK")

# Check each recent cast for similarity
while IFS= read -r recent_text; do
  [[ -z "$recent_text" ]] && continue

  NORMALIZED_RECENT=$(normalize_text "$recent_text")
  SIMILARITY=$(calculate_similarity "$NORMALIZED_CHECK" "$NORMALIZED_RECENT")

  # Check if similarity exceeds threshold
  # Use bc for floating point comparison
  if (( $(echo "$SIMILARITY >= $SIMILARITY_THRESHOLD" | bc -l) )); then
    # Found similar post - skip
    echo "duplicate"
    echo "{\"similar_post\":\"$recent_text\",\"similarity\":$SIMILARITY}" >&2
    exit 1
  fi
done <<< "$RECENT_CASTS"

# No similar posts found, safe to post
echo "safe"
exit 0
