#!/usr/bin/env bash
set -euo pipefail

# fc_thread.sh — Build and post a Farcaster thread
# Posts root cast, then child casts as replies to build a thread.
# Supports multi-line content via stdin (--text -) or files (--text @file).
# Supports --listing (embed URL) and --artwork (embed cast hash) options.
# Updated Argument Parsing: Handles global options separately from content options.

NEYNAR_BASE="https://api.neynar.com/v2/farcaster"
API_KEY="${NEYNAR_API_KEY:-}"
SIGNER="${NEYNAR_SIGNER_UUID:-}"
CHANNEL=""

# Storage
ROOT_TEXT=""
CHILD_TEXTS=()
LISTINGS=()
ARTWORKS=()

# Safeguards
SKIP_DEDUP_CHECK="${FC_SKIP_DEDUP_CHECK:-0}"
SKIP_COOLDOWN="${FC_SKIP_COOLDOWN:-0}"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m'

# --- Helper Functions ---

read_content() {
  local arg="$1"
  if [[ "$arg" == "-" ]]; then
    # Read from stdin until EOF
    cat
  elif [[ -f "$arg" ]]; then
    # Read from file
    cat "$arg"
  else
    # Direct string (or @username in listings/artworks)
    printf '%s' "$arg"
  fi
}

# --- Safeguard Functions ---

# Generate topic hash from text for cooldown tracking
generate_topic() {
  local text="$1"
  # Extract first 3 significant words (ignore common stop words)
  echo "$text" | tr '[:upper:]' '[:lower:]' | tr -d '[:punct:]' | \
    awk '{
      for(i=1;i<=NF;i++) {
        # Skip common words
        if($i !~ /^(the|and|for|are|but|not|you|all|can|had|her|was|one|our|out|what|with|this|that|from|have|been|about|into|just|over|after|your|they|this|that|their|would|there|which|these|so|some|has|will|more|when|than|like|very|just|such|should|could|would|were|being|been|have|had|does|did|much|must|can|may|might|should|would|did|was|were|am|is|are|been|being|has|have|had|do|does|did|will|would|shall|should|may|might|could|can|must)$/) {
          words[++j] = $i
          if(j >= 3) break
        }
      }
      print words[1], words[2], words[3]
    }' | tr -d '\n' | tr ' ' '-'
}

# Check dedup and cooldown before posting
check_post_safety() {
  local text="$1"

  # Generate topic from root text
  local topic=$(generate_topic "$text")

  # Check cooldown (unless skipped)
  if [[ "$SKIP_COOLDOWN" != "1" ]]; then
    local cooldown_check=$(/root/.openclaw/workspace-conductor/skills/farcaster-skill/scripts/fc_cooldown.sh check "$topic" 2>/dev/null || echo "error")

    if [[ "$cooldown_check" == "in_cooldown" ]]; then
      echo -e "${RED}⚠️  Topic in cooldown. Skipping post to prevent duplicate loop.${NC}" >&2
      echo -e "  Topic: $topic" >&2
      return 1
    fi
  fi

  # Check for recent duplicates (unless skipped)
  if [[ "$SKIP_DEDUP_CHECK" != "1" ]]; then
    # Set SIGNER_FID from signer UUID lookup or use env var
    local signer_fid="${NEYNAR_SIGNER_FID:-}"

    # If FID not set, try to get it from the signer
    if [[ -z "$signer_fid" ]]; then
      local signer_info=$(curl -sS "$NEYNAR_BASE/signer?signer_uuid=$SIGNER&api_key=$API_KEY")
      signer_fid=$(echo "$signer_info" | jq -r '.signer.fid // empty')
    fi

    if [[ -n "$signer_fid" ]]; then
      export NEYNAR_SIGNER_FID="$signer_fid"
      export NEYNAR_API_KEY="$API_KEY"

      local dup_check=$(/root/.openclaw/workspace-conductor/skills/farcaster-skill/scripts/fc_check_recent.sh "$text" 5 0.6 2>/dev/null || echo "error")

      if [[ "$dup_check" == "duplicate" ]]; then
        echo -e "${RED}⚠️  Similar post detected in last 5 minutes. Skipping to prevent duplicate.${NC}" >&2
        return 1
      fi
    fi
  fi

  return 0
}

# Mark post as successful (for cooldown)
mark_post_success() {
  local text="$1"
  local topic=$(generate_topic "$text")

  if [[ "$SKIP_COOLDOWN" != "1" ]]; then
    /root/.openclaw/workspace-conductor/skills/farcaster-skill/scripts/fc_cooldown.sh set "$topic" >/dev/null 2>&1 || true
  fi
}

usage() {
  cat <<'EOF'
Usage: fc_thread.sh <root_message> [options...]

Builds a Farcaster thread:
- First cast is the root message
- Subsequent casts are replies to the root message (builds a thread)

Global Options (must come before root_message):
  --api-key KEY        Neynar API key (or set NEYNAR_API_KEY)
  --signer UUID        Signer UUID (or set NEYNAR_SIGNER_UUID)
  --channel ID        Post to channel (e.g. "cryptoart", "base")

Content Options (must come after root_message):
  --text ARG          Add a text child cast (can be used multiple times)
                        ARG can be:
                        - "quoted string" (single line)
                        - - (read from stdin until EOF)
                        - @filename (read from file)
  --listing ARG       Add a listing child cast with embed URL
                        Format: "Artist — Title https://..."
                        Extracts URL for embed automatically
  --artwork HASH      Add an artwork embed child cast (cast hash only)
                        Format: "Piece Name 0xabc..."
                        Embeds cast hash as artwork

Examples:
  # Simple thread with direct text
  fc_thread.sh "Good morning!" \
    --text "Crypto market is up 📈" \
    --text "New art dropped today 🎨"

  # Thread with listing embed (URL extracted)
  fc_thread.sh "📊 Cryptoart Auctions Ending Soon" \
    --listing "@alice — Sunrise Series https://cryptoart.social/listing/123"

  # Thread with listing embed (Explicit URL)
  fc_thread.sh "📊 Cryptoart Auctions Ending Soon" \
    --listing "@bob — Abstract Waves https://example.com/auction/456"

  # Thread with artwork embed
  fc_thread.sh "Featured pieces this week:" \
    --artwork "0xabc123def456..." \
    --artwork "0xdef456789abc..."

  # Thread in /cryptoart channel
  fc_thread.sh --channel cryptoart "Morning thoughts:" \
    --text "First point..." \
    --text "Second point..."

  # Multi-line content via heredoc
  fc_thread.sh "📊 Weekly Digest" \
    --text - <<'TEXT'
Today's highlights:
• Market volume up 15%
• 3 new artist mints
TEXT

  # Multi-line content from file
  fc_thread.sh "📊 Monthly Recap" \
    --text @/path/to/recap.txt

EOF
  exit 0
}

# --- Argument Parsing Logic ---

# Phase 1: Parse Global Options
# These (--api-key, --signer, --channel) must appear BEFORE the root message.
while [[ $# -gt 0 && "$1" == --* ]]; do
  case "$1" in
    --api-key)
      API_KEY="$2"
      shift 2
      ;;
    --signer)
      SIGNER="$2"
      shift 2
      ;;
    --channel)
      CHANNEL="$2"
      shift 2
      ;;
    -h|--help)
      usage
      ;;
    *)
      echo "Unknown global option: $1" >&2
      usage
      ;;
  esac
done

# Phase 2: Set Root Message
# The first non-option argument is the root message.
if [[ $# -eq 0 ]]; then
  echo "Error: Root message is required." >&2
  usage
fi

ROOT_TEXT="$1"
shift

# Phase 3: Parse Content Options
# Remaining arguments are content options (--text, --listing, --artwork)
while [[ $# -gt 0 ]]; do
  case "$1" in
    --text)
      CHILD_TEXTS+=("$(read_content "$2")")
      shift 2
      ;;
    --listing)
      LISTINGS+=("$(read_content "$2")")
      shift 2
      ;;
    --artwork)
      ARTWORKS+=("$2")
      shift 2
      ;;
    *)
      echo "Unknown content option: $1" >&2
      usage
      ;;
  esac
done

# --- Validation ---

if [[ -z "$API_KEY" ]]; then
  echo '{"error":"NEYNAR_API_KEY not set. Use --api-key or export NEYNAR_API_KEY."}' >&2
  exit 1
fi

if [[ -z "$SIGNER" ]]; then
  echo '{"error":"NEYNAR_SIGNER_UUID not set. Use --signer or export NEYNAR_SIGNER_UUID."}' >&2
  exit 1
fi

# --- Posting Logic ---

# Safety check before posting
echo -e "${GREEN}Checking post safety...${NC}"
if ! check_post_safety "$ROOT_TEXT"; then
  echo -e "${RED}Post safety check failed. Aborting.${NC}" >&2
  exit 1
fi

# Post root cast
echo -e "${GREEN}Posting root cast...${NC}"

POST_ROOT_BODY=$(jq -n --arg s "$SIGNER" --arg t "$ROOT_TEXT" '{signer_uuid: $s, text: $t}')
[[ -n "$CHANNEL" ]] && POST_ROOT_BODY=$(echo "$POST_ROOT_BODY" | jq -n --arg c "$CHANNEL" '. + {channel_id: $c}')

RESPONSE=$(curl -sS --connect-timeout 10 --max-time 30 -w "\n%{http_code}" -X POST "$NEYNAR_BASE/cast" \
  -H "x-api-key: $API_KEY" \
  -H "Content-Type: application/json" \
  -d "$POST_ROOT_BODY")

HTTP_CODE=$(echo "$RESPONSE" | tail -1)
RESP_BODY=$(echo "$RESPONSE" | sed '$d')

if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
  PARENT_HASH=$(echo "$RESP_BODY" | jq -r '.cast.hash')
  echo -e "${GREEN}✓ Root cast posted${NC}"
  echo -e "  Hash: $PARENT_HASH"
  echo ""

  # Mark as successful to prevent retries
  mark_post_success "$ROOT_TEXT"
else
  echo "$RESP_BODY" | jq -r --argjson s "$HTTP_CODE" '. + {status: $s}' >&2
  exit 1
fi

# Post --text children
CHILD_COUNT=0

for CHILD_TEXT in "${CHILD_TEXTS[@]}"; do
  echo -e "${GREEN}Posting child #$((CHILD_COUNT + 1)) (text)...${NC}"

  POST_BODY=$(jq -n --arg s "$SIGNER" --arg t "$CHILD_TEXT" --arg p "$PARENT_HASH" '{signer_uuid: $s, text: $t, parent: $p}')
  [[ -n "$CHANNEL" ]] && POST_BODY=$(echo "$POST_BODY" | jq -n --arg c "$CHANNEL" '. + {channel_id: $c}')

  RESPONSE=$(curl -sS --connect-timeout 10 --max-time 30 -w "\n%{http_code}" -X POST "$NEYNAR_BASE/cast" \
    -H "x-api-key: $API_KEY" \
    -H "Content-Type: application/json" \
    -d "$POST_BODY")

  HTTP_CODE=$(echo "$RESPONSE" | tail -1)
  RESP_BODY=$(echo "$RESPONSE" | sed '$d')

  if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
    CHILD_HASH=$(echo "$RESP_BODY" | jq -r '.cast.hash')
    echo -e "${GREEN}✓ Child cast posted${NC}"
    echo -e "  Hash: $CHILD_HASH"

    # Update parent hash for next child
    PARENT_HASH="$CHILD_HASH"
    CHILD_COUNT=$((CHILD_COUNT + 1))

    # Small delay between posts to avoid rate limits
    sleep 1
  else
    echo "$RESP_BODY" | jq -r --argjson s "$HTTP_CODE" '. + {status: $s}' >&2
    exit 1
  fi
done

# Post --listing children
for LISTING_TEXT in "${LISTINGS[@]}"; do
  echo -e "${GREEN}Posting listing cast...${NC}"

  # Extract URL from listing text for embed (find https://... and get everything to end)
  LISTING_URL=$(echo "$LISTING_TEXT" | sed -n 's/.*\(https:\/\/[^ ]*\).*/\1/p')

  # If no URL found, use full text as caption (unlikely case for --listing)
  if [[ -z "$LISTING_URL" ]]; then
    LISTING_URL="$LISTING_TEXT"
  fi

  # Prepare embed JSON structure
  LISTING_EMBED=$(echo "$LISTING_URL" | jq -nR '{url: $}')

  POST_BODY=$(jq -n --arg s "$SIGNER" --arg t "$LISTING_TEXT" --arg p "$PARENT_HASH" '{signer_uuid: $s, text: $t, parent: $p, embeds: [$e]}')
  [[ -n "$CHANNEL" ]] && POST_BODY=$(echo "$POST_BODY" | jq -n --arg c "$CHANNEL" '. + {channel_id: $c}')

  RESPONSE=$(curl -sS --connect-timeout 10 --max-time 30 -w "\n%{http_code}" -X POST "$NEYNAR_BASE/cast" \
    -H "x-api-key: $API_KEY" \
    -H "Content-Type: application/json" \
    -d "$POST_BODY")

  HTTP_CODE=$(echo "$RESPONSE" | tail -1)
  RESP_BODY=$(echo "$RESPONSE" | sed '$d')

  if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
    LISTING_HASH=$(echo "$RESP_BODY" | jq -r '.cast.hash')
    echo -e "${GREEN}✓ Listing cast posted${NC}"
    echo -e "  Hash: $LISTING_HASH"

    # Update parent hash for next child
    PARENT_HASH="$LISTING_HASH"
    CHILD_COUNT=$((CHILD_COUNT + 1))

    sleep 1
  else
    echo "$RESP_BODY" | jq -r --argjson s "$HTTP_CODE" '. + {status: $s}' >&2
    exit 1
  fi
done

# Post --artwork children
for ARTWORK_HASH in "${ARTWORKS[@]}"; do
  # Skip empty artwork hash
  [[ -z "$ARTWORK_HASH" ]] && continue

  echo -e "${GREEN}Posting artwork embed...${NC}"

  # Prepare embed JSON structure (cast_id must be hash)
  ARTWORK_EMBED=$(echo "$ARTWORK_HASH" | jq -nR '{"cast_id": {"hash": "'"$ARTWORK_HASH"'"}}}')

  # Build a minimal text for the cast (hash as ref)
  CAST_TEXT="Featured: $ARTWORK_HASH"

  POST_BODY=$(jq -n --arg s "$SIGNER" --arg t "$CAST_TEXT" --arg p "$PARENT_HASH" '{signer_uuid: $s, text: $t, parent: $p, embeds: [$e]}')
  [[ -n "$CHANNEL" ]] && POST_BODY=$(echo "$POST_BODY" | jq -n --arg c "$CHANNEL" '. + {channel_id: $c}')

  RESPONSE=$(curl -sS --connect-timeout 10 --max-time 30 -w "\n%{http_code}" -X POST "$NEYNAR_BASE/cast" \
    -H "x-api-key: $API_KEY" \
    -H "Content-Type: application/json" \
    -d "$POST_BODY")

  HTTP_CODE=$(echo "$RESPONSE" | tail -1)
  RESP_BODY=$(echo "$RESPONSE" | sed '$d')

  if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
    EMBED_HASH=$(echo "$RESP_BODY" | jq -r '.cast.hash')
    echo -e "${GREEN}✓ Artwork cast posted${NC}"
    echo -e "  Hash: $EMBED_HASH"

    # Update parent hash for next child
    PARENT_HASH="$EMBED_HASH"
    CHILD_COUNT=$((CHILD_COUNT + 1))

    sleep 1
  else
    echo "$RESP_BODY" | jq -r --argjson s "$HTTP_CODE" '. + {status: $s}' >&2
    exit 1
  fi
done

echo -e "${GREEN}Thread complete!${NC}"
echo -e "  Total casts: $((CHILD_COUNT + 1))"
