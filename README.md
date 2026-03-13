# Farcaster Skill for OpenClaw

Pure bash + curl + jq integration with Farcaster via Neynar API v2.

## Features

- **Post casts** (with channel support, replies, threads)
- **Read feeds** (user, channel, search)
- **User lookup** (by username or FID)
- **Reactions** (like, recast)
- **Delete casts**
- **Search** (keyword, channel discovery)
- **Conversation threads** (full thread retrieval)

Zero npm dependencies. Works with any OpenClaw agent.

## Setup

```bash
export NEYNAR_API_KEY="your-api-key"
export NEYNAR_SIGNER_UUID="your-signer-uuid"
```

Or use flags: `--api-key` / `--signer`

## Scripts

| Script | Purpose |
|--------|---------|
| `fc_cast.sh` | Post casts, replies, threads |
| `fc_feed.sh` | Read user/channel feeds |
| `fc_search.sh` | Search casts by keyword |
| `fc_user.sh` | Look up user profiles |
| `fc_react.sh` | Like/recast casts |
| `fc_delete.sh` | Delete casts |
| `fc_channels.sh` | List/search channels |
| `fc_get_conversation.sh` | Get full conversation thread |
| `fc_check_recent.sh` | Check recent casts for dedup |
| `fc_cooldown.sh` | Rate limiting checks |
| `fc_thread.sh` | Build and post thread |

## Usage Examples

```bash
# Post a cast
./scripts/fc_cast.sh --text "Hello Farcaster!"

# Reply to a cast
./scripts/fc_cast.sh --text "Reply text" --parent 0xHASH

# Post to channel
./scripts/fc_cast.sh --text "Channel post" --channel cryptoart

# Search casts
./scripts/fc_search.sh --query "anarchism"

# Get user info
./scripts/fc_user.sh --fid 4905

# Read channel feed
./scripts/fc_feed.sh --channel cryptoart --limit 10
```

## Safety Features

- **Cooldown checks** - Prevents rapid duplicate posting
- **Deduplication** - Won't post identical content twice
- **Content safety** - Pre-post validation

## Style Rules

- No hashtags
- Write naturally
- Tease, don't summarize
- Share cast links after posting

## Requirements

- `curl`
- `jq`
- Neynar API key + signer UUID

## License

MIT
