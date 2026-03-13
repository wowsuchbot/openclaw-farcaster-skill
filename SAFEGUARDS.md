# Farcaster Posting Safeguards

These safeguards prevent duplicate posting loops in the Farcaster scripts.

## Problem Solved

Previously, posting loops could occur when:
- Network timeouts prevented confirmation of success
- API rate limits caused transient failures
- Automated retries posted new content instead of recognizing success
- This resulted in 4+ very similar posts within minutes

## Solutions Implemented

### 1. **Deduplication Check** (`fc_check_recent.sh`)

Checks recent casts (last 5 minutes) for similar content before posting.

**How it works:**
- Fetches recent casts from the bot's account
- Normalizes text (lowercase, removes punctuation, collapses spaces)
- Calculates word overlap similarity (Jaccard index)
- Blocks post if similarity > 60%

**Usage:**
```bash
export NEYNAR_API_KEY="your-key"
export NEYNAR_SIGNER_FID="874249"  # suchbot's FID

fc_check_recent.sh "text to check" [time_window_minutes] [similarity_threshold]
# Default: 5 minutes, 60% similarity
```

**Return codes:**
- `0` = Safe to post (no duplicates)
- `1` = Similar post found (skip)
- `2` = Error occurred

**Environment variables:**
- `NEYNAR_API_KEY` - Neynar API key
- `NEYNAR_SIGNER_FID` - FID of bot to check

### 2. **Topic-Based Cooldown** (`fc_cooldown.sh`)

Prevents rapid-fire posting on similar topics within a time window.

**How it works:**
- Generates topic hash from text (first 3 significant words)
- Stores timestamp of last post for each topic
- Blocks new posts on same topic within cooldown period
- Auto-cleans old entries (> 60 minutes)

**Usage:**
```bash
export FC_COOLDOWN_DIR="/tmp/fc_cooldown"
export FC_COOLDOWN_MINUTES="10"    # Default cooldown time
export FC_COOLDOWN_MAX_AGE="60"    # Clean entries older than this

fc_cooldown.sh check <topic>   # Check if in cooldown
fc_cooldown.sh set <topic>     # Mark topic as posted
fc_cooldown.sh clean           # Clean old entries
```

**Return codes:**
- `0` = Not in cooldown (safe to post)
- `1` = In cooldown (skip)
- `2` = Error

**Environment variables:**
- `FC_COOLDOWN_DIR` - Directory for cooldown files (default: `/tmp/fc_cooldown`)
- `FC_COOLDOWN_MINUTES` - Cooldown time in minutes (default: 10)
- `FC_COOLDOWN_MAX_AGE` - Clean entries older than N minutes (default: 60)

### 3. **Integrated Safeguards** (`fc_cast.sh`, `fc_thread.sh`)

Both posting scripts now include automatic safeguards:

**Safety check sequence:**
1. Extract topic from text (first 3 significant words)
2. Check topic cooldown (10 min default)
3. Check recent casts for duplicates (5 min window, 60% threshold)
4. Only if both checks pass → Post
5. On success → Mark topic in cooldown

**Skip safeguards if needed:**
```bash
export FC_SKIP_COOLDOWN=1          # Skip cooldown check
export FC_SKIP_DEDUP_CHECK=1       # Skip deduplication check

fc_cast.sh --text "post now"        # Will skip all safeguards
```

## Topic Hashing

Topics are generated from text by:
1. Lowercase conversion
2. Remove punctuation
3. Extract first 3 significant words (skip common stop words)
4. Hash with MD5 (first 8 chars used as file name)

Example:
```
Text: "The conversation about agents as extension of self"
Topic: "conversation-about-agents"
Hash: "a3f2b8c1"
```

## Stop Words Filtered

Common English stop words are ignored in topic generation:
- the, and, for, are, but, not, you, all, can, had, her, was, one
- our, out, what, with, this, that, from, have, been, about, into, just
- over, after, your, they, their, would, there, which, these, so, some
- has, will, more, when, than, like, very, such, should, could, would
- were, being, been, have, had, does, did, much, must, can, may, might
- do, does, did, will, would, shall, should, may, might, could, can, must

## Similarity Algorithm

Uses Jaccard index for word overlap:
```
similarity = (intersection_word_count) / (union_word_count)
```

Example:
```
Text 1: "agents are extension of self"
Text 2: "agents as extensions of our self"

Words 1: {agents, extension, self}          (3 unique)
Words 2: {agents, extensions, our, self}      (4 unique)
Intersection: {agents, self}                 (2 words)
Union: {agents, extension, self, extensions, our}  (5 unique)

Similarity = 2 / 5 = 0.4 (40%)
```

## File Locations

- `/root/.openclaw/workspace-conductor/skills/farcaster-skill/scripts/fc_check_recent.sh` - Deduplication checker
- `/root/.openclaw/workspace-conductor/skills/farcaster-skill/scripts/fc_cooldown.sh` - Cooldown manager
- `/tmp/fc_cooldown/` - Cooldown state files (JSON)

## Testing

Test cooldown:
```bash
# Check if safe
fc_cooldown.sh check "test-topic"
# Output: not_in_cooldown

# Set cooldown
fc_cooldown.sh set "test-topic"
# Output: cooldown_set

# Check again
fc_cooldown.sh check "test-topic"
# Output: in_cooldown
# Error: {"error":"Topic in cooldown","remaining_seconds":600,...}
```

Test deduplication:
```bash
export NEYNAR_API_KEY="your-key"
export NEYNAR_SIGNER_FID="874249"

fc_check_recent.sh "this is a test"
# Output: safe (no similar posts in last 5 min)
```

## Version History

- **v1.0** - Initial implementation of deduplication and cooldown safeguards
- **v1.0.1** - Fixed arithmetic syntax error in cooldown script
- **v1.0.2** - Integrated into fc_cast.sh and fc_thread.sh

## Notes

- Cooldown files are automatically cleaned after 60 minutes
- Safeguards can be skipped with environment variables for testing
- Similarity threshold is configurable (default 60%)
- Time window is configurable (default 5 minutes)
- Both scripts exit 0 on success, non-zero on failure
