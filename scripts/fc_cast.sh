#!/usr/bin/env bash
set -euo pipefail

# fc_cast.sh — Post a cast to Farcaster via Neynar v2 API
# Supports text, embeds (URL or cast), channel, and reply-to.
# Version 1.0.2 - Added deduplication and cooldown safeguards to prevent duplicate posting loops

NEYNAR_BASE="https://api.neynar.com/v2/farcaster"
API_KEY="${NEYNAR_API_KEY:-}"
SIGNER="${NEYNAR_SIGNER_UUID:-}"
TEXT=""
EMBEDS=()
EMBED_CASTS=()
CHANNEL=""
PARENT=""
IDEM=""

# Safeguards
SKIP_DEDUP_CHECK="${FC_SKIP_DEDUP_CHECK:-0}"
SKIP_COOLDOWN="${FC_SKIP_COOLDOWN:-0}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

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

  # Generate topic from text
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
Usage: fc_cast.sh --text "message" [options]

Options:
  --text TEXT            Cast text (required, max 320 chars)
  --embed URL            Embed a URL (creates link preview card). Can use twice (max 2).
                         Images: auto-detect and display
                         Links: show preview card with title/description
  --embed-cast HASH      Embed another cast by hash (+ --embed-cast-fid FID)
  --embed-cast-fid FID   FID of the embedded cast's author
  --channel ID           Post to a channel (e.g., "base", "farcaster")
  --parent HASH          Reply to a cast (parent hash or URL)
  --idem KEY             Idempotency key (prevents duplicate posts)
  --api-key KEY          Neynar API key (or set NEYNAR_API_KEY)
  --signer UUID          Signer UUID (or set NEYNAR_SIGNER_UUID)
  -h, --help             Show this help

Examples:
  fc_cast.sh --text "Hello Farcaster!"
  fc_cast.sh --text "Look at this" --embed "https://example.com" --channel "base"
  fc_cast.sh --text "My website: https://bot.mxjxn.xyz"
  fc_cast.sh --text "Great thread!" --parent "0xabc123..."

Link Attachment:
  - Option 1: Plain URL in text (auto-linking): --text "Check: https://example.com"
  - Option 2: URL as embed (preview card): --text "Check this" --embed "https://example.com"
  - Option 3: Both (text + preview): --text "Check: https://example.com" --embed "https://example.com"

Version 1.0.1 - Added validation to prevent flags being interpreted as content
EOF
  exit 0
}

EMBED_CAST_FID=""

# Validate: Ensure we have required flags before processing
# This prevents the bug where flags like --json or --cast are posted as content
VALIDATION_FAILED=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --text) 
      TEXT="$2"
      shift 2
      # Validate that text doesn't start with --
      if [[ "$TEXT" == --* ]]; then
        echo "${RED}Error: --text content cannot start with --${NC}" >&2
        echo "${RED}This might indicate a bug where flags were passed as content${NC}" >&2
        echo "${YELLOW}Check your calling script to ensure arguments are correctly formatted${NC}" >&2
        VALIDATION_FAILED=true
      fi
      ;;
    --embed) 
      if [[ "$2" == --* ]]; then
        echo "${RED}Error: --embed URL cannot start with --${NC}" >&2
        VALIDATION_FAILED=true
      fi
      EMBEDS+=("$2")
      shift 2
      ;;
    --embed-cast) 
      if [[ "$2" == --* ]]; then
        echo "${RED}Error: --embed-cast HASH cannot start with --${NC}" >&2
        VALIDATION_FAILED=true
      fi
      EMBED_CASTS+=("$2")
      shift 2
      ;;
    --embed-cast-fid) 
      if [[ "$2" == --* ]]; then
        echo "${RED}Error: --embed-cast-fid FID cannot start with --${NC}" >&2
        VALIDATION_FAILED=true
      fi
      EMBED_CAST_FID="$2"
      shift 2
      ;;
    --channel) 
      if [[ "$2" == --* ]]; then
        echo "${RED}Error: --channel ID cannot start with --${NC}" >&2
        VALIDATION_FAILED=true
      fi
      CHANNEL="$2"
      shift 2
      ;;
    --parent) 
      if [[ "$2" == --* ]]; then
        echo "${RED}Error: --parent HASH cannot start with --${NC}" >&2
        VALIDATION_FAILED=true
      fi
      PARENT="$2"
      shift 2
      ;;
    --idem) 
      if [[ "$2" == --* ]]; then
        echo "${RED}Error: --idem KEY cannot start with --${NC}" >&2
        VALIDATION_FAILED=true
      fi
      IDEM="$2"
      shift 2
      ;;
    --api-key) 
      if [[ "$2" == --* ]]; then
        echo "${RED}Error: --api-key KEY cannot start with --${NC}" >&2
        VALIDATION_FAILED=true
      fi
      API_KEY="$2"
      shift 2
      ;;
    --signer) 
      if [[ "$2" == --* ]]; then
        echo "${RED}Error: --signer UUID cannot start with --${NC}" >&2
        VALIDATION_FAILED=true
      fi
      SIGNER="$2"
      shift 2
      ;;
    --json|--cast) 
      echo "${RED}Error: $1 is not a valid flag for fc_cast.sh${NC}" >&2
      echo "${YELLOW}This may indicate that $1 was passed as the message content.${NC}" >&2
      echo "${YELLOW}Ensure your script uses: fc_cast.sh --text \"message\" --option \"value\"${NC}" >&2
      VALIDATION_FAILED=true
      shift 2
      ;;
    -h|--help) usage ;;
    *) 
      echo "${YELLOW}Unknown option: $1${NC}" >&2
      shift 
      ;;
  esac
done

# Exit if validation failed
if [[ "$VALIDATION_FAILED" == "true" ]]; then
  echo "${RED}Validation failed. Please fix your script call.${NC}" >&2
  exit 1
fi

# Check required variables
if [[ -z "$API_KEY" ]]; then
  echo "${RED}Error: NEYNAR_API_KEY not set. Use --api-key or export NEYNAR_API_KEY.${NC}" >&2
  exit 1
fi

if [[ -z "$SIGNER" ]]; then
  echo "${RED}Error: NEYNAR_SIGNER_UUID not set. Use --signer or export NEYNAR_SIGNER_UUID.${NC}" >&2
  exit 1
fi

if [[ -z "$TEXT" ]]; then
  echo "${RED}Error: --text is required${NC}" >&2
  exit 1
fi

# Build JSON body
BODY=$(jq -n --arg signer "$SIGNER" --arg text "$TEXT" '{signer_uuid: $signer, text: $text}')

# Add embeds (URL embeds)
if [[ ${#EMBEDS[@]} -gt 0 ]]; then
  EMBED_JSON="[]"
  for url in "${EMBEDS[@]}"; do
    EMBED_JSON=$(echo "$EMBED_JSON" | jq --arg u "$url" '. + [{"url": $u}]')
  done
  BODY=$(echo "$BODY" | jq --argjson e "$EMBED_JSON" '. + {embeds: $e}')
fi

# Add cast embeds
if [[ ${#EMBED_CASTS[@]} -gt 0 ]]; then
  EXISTING=$(echo "$BODY" | jq '.embeds // []')
  for hash in "${EMBED_CASTS[@]}"; do
    if [[ -n "$EMBED_CAST_FID" ]]; then
      EXISTING=$(echo "$EXISTING" | jq --arg h "$hash" --argjson f "$EMBED_CAST_FID" '. + [{"cast_id": {"hash": $h, "fid": $f}}]')
    else
      echo "${RED}Error: --embed-cast-fid is required when using --embed-cast${NC}" >&2
      exit 1
    fi
  done
  BODY=$(echo "$BODY" | jq --argjson e "$EXISTING" '. + {embeds: $e}')
fi

# Add optional fields
if [[ -n "$CHANNEL" ]]; then
  BODY=$(echo "$BODY" | jq --arg c "$CHANNEL" '. + {channel_id: $c}')
fi

if [[ -n "$PARENT" ]]; then
  BODY=$(echo "$BODY" | jq --arg p "$PARENT" '. + {parent: $p}')
fi

if [[ -n "$IDEM" ]]; then
  BODY=$(echo "$BODY" | jq --arg i "$IDEM" '. + {idem: $i}')
fi

# Safety check before posting
echo -e "${GREEN}Checking post safety...${NC}"
if ! check_post_safety "$TEXT"; then
  echo -e "${RED}Post safety check failed. Aborting.${NC}" >&2
  exit 1
fi

# Make the request
RESP=$(curl -sS --connect-timeout 10 --max-time 30 -w "\n%{http_code}" -X POST "$NEYNAR_BASE/cast" \
  -H "x-api-key: $API_KEY" \
  -H "Content-Type: application/json" \
  -d "$BODY")

HTTP_CODE=$(echo "$RESP" | tail -1)
RESP_BODY=$(echo "$RESP" | sed '$d')

if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
  echo "${GREEN}Success${NC}: Cast posted successfully"
  echo "$RESP_BODY" | jq '{success: .success, hash: .cast.hash, author_fid: .cast.author.fid, text: .cast.text}'

  # Mark as successful to prevent retries
  mark_post_success "$TEXT"
else
  echo "${YELLOW}Failed${NC}: HTTP $HTTP_CODE"
  echo "$RESP_BODY" | jq -r --argjson s "$HTTP_CODE" '. + {status: $s}' >&2
  exit 1
fi
