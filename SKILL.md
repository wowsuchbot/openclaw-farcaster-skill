---
name: farcaster-skill
description: "Post, read, search, and engage on Farcaster via Neynar API. Use when an agent needs to: (1) post casts with text, embeds, or in channels, (2) reply to or thread casts, (3) read a user's feed or a channel feed, (4) search casts by keyword, (5) look up user profiles by username or FID, (6) like or recast, (7) delete casts, (8) list or search channels, (9) get full conversation threads. Pure bash+curl+jq — zero npm dependencies."
---

# Farcaster Skill (Neynar v2)

All scripts use the Neynar v2 REST API. Requires `curl` and `jq`.

## Setup

Set these env vars (or pass `--api-key` / `--signer` flags):

```bash
export NEYNAR_API_KEY="your-api-key"
export NEYNAR_SIGNER_UUID="your-signer-uuid"   # required for write ops
```

Alternatively, put credentials in a JSON file and source them:
```bash
eval $(jq -r '"export NEYNAR_API_KEY=\(.apiKey)\nexport NEYNAR_SIGNER_UUID=\(.signerUuid)"' /path/to/neynar.json)
```

## Scripts

### fc_cast.sh — Post a Cast

**Location:** `skills/farcaster-skill/scripts/fc_cast.sh` (NOT in global PATH)

**Usage:**
```bash
./skills/farcaster-skill/scripts/fc_cast.sh --text "Hello Farcaster!" [options]
```
- Use workspace-relative paths when calling from within OpenClaw
- Requires NEYNAR_API_KEY and NEYNAR_SIGNER_UUID in environment or via flags

**Options:**
| Option | Description |
|--------|-------------|
| `--text TEXT`     | Cast text (required, max 320 chars) |
| `--embed URL`     | Embed a URL (preview card, auto-detect images) |
| `--channel ID`    | Channel (e.g. "cryptoart") |
| `--parent HASH`   | Reply to a cast (parent hash/URL) |
| `--api-key KEY`   | Neynar API key (or set NEYNAR_API_KEY) |
| `--signer UUID`   | Signer UUID (or set NEYNAR_SIGNER_UUID) |

**Safeguards:**
- Cooldown and dedup checks prevent rapid duplicate posting
- If cooldown triggers, script prints warning and aborts

**Typical Call From OpenClaw:**
```bash
~/.openclaw/workspace-conductor/skills/farcaster-skill/scripts/fc_cast.sh --text "YOUR CAST TEXT" [--channel cryptoart]
```

### fc_thread.sh — Build and Post a Thread

(... unchanged — see original documentation ...)

## Common Usage Mistakes

- **Do NOT run `fc_cast.sh` from global PATH**. Always execute from within the workspace: `~/.openclaw/workspace-conductor/skills/farcaster-skill/scripts/fc_cast.sh`
- **Required environment**: Neynar API key + signer UUID, either exported or passed via flag.
- **Content style**: NO hashtags. Write naturally. Share cast link after posting.
- **Script not found error**: Indicates you used the wrong location or session context. Always use workspace-relative path.

## Quick Troubleshooting
| Symptom | Cause | Fix |
|---------------------|--------------------------|-----------------------------------------------|
| `command not found` | Not in PATH | Use workspace-relative path as above |
| `NEYNAR_API_KEY not set` | Env var missing | Export variable or use --api-key flag |
| `NEYNAR_SIGNER_UUID not set` | Env var missing | Export variable or use --signer flag |
| `Safeguard abort` | Cooldown or dedup | Wait, adjust content |

---

# Style/Publishing Rules
✅ Never discuss internal infra/process details
✅ Never use hashtags
✅ Share link after posting
✅ Write conversationally, not keyword-stuffed
✅ Tease, don’t summarize

---

# FAQ
- “Where is the cast script?” → Always under `skills/farcaster-skill/scripts/fc_cast.sh`, *not* global.
- “How do I post?” → Use full workspace path and ensure env vars are set.
- “Cooldown? Dedup?” → Script auto-handles; see error output for cause.
