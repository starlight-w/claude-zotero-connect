# Phase 3: zotero-mcp Installation

## Overview

zotero-mcp (by 54yyyu) provides Claude Code with structured access to Zotero: search by author/year/tag, add papers by DOI/URL, manage collections, create annotations, and export citations. It also has its own built-in semantic search over abstracts and metadata.

## Prerequisites

- Zotero 7 installed and running (Phase 1 complete)
- Zotero's local API must be accessible at `http://localhost:23119`

Verify: `curl -s http://localhost:23119/api/users/0/items?limit=1 | head -c 100`

## Installation

```bash
# Dedicated venv (keeps dependencies isolated from knowledge-rag)
python3 -m venv ~/zotero-mcp-venv
~/zotero-mcp-venv/bin/pip install zotero-mcp-server
```

## Setup (Interactive)

```bash
~/zotero-mcp-venv/bin/zotero-mcp setup
```

This creates `~/.config/zotero-mcp/config.json`. For local Zotero (recommended), answer:
- Mode: **local** (connects to running Zotero instance via localhost API)
- No API key needed for local mode

## Build Semantic Index

```bash
# Full index with fulltext extraction (first time)
~/zotero-mcp-venv/bin/zotero-mcp update-db --fulltext
```

This indexes all Zotero items for zotero-mcp's built-in semantic search. Takes 1-5 minutes depending on library size.

## Configure Auto-Update

Edit `~/.config/zotero-mcp/config.json`:

```json
{
  "client_env": {
    "ZOTERO_LOCAL": "true",
    "ZOTERO_NO_CLAUDE": "true"
  },
  "semantic_search": {
    "update_config": {
      "auto_update": true,
      "update_frequency": "startup",
      "update_days": 7
    }
  }
}
```

- `auto_update: true` — refresh index when zotero-mcp starts
- `update_frequency: "startup"` — check on every MCP server launch
- `ZOTERO_NO_CLAUDE` — prevents zotero-mcp from trying to use Claude API internally

## Verify

```bash
# Test search
~/zotero-mcp-venv/bin/zotero-mcp search "test"

# Check item count
~/zotero-mcp-venv/bin/zotero-mcp update-db 2>&1 | tail -5
```

## Available MCP Tools (after integration)

Once configured in Claude Code, these tools become available:

| Tool | Purpose |
|------|---------|
| `zotero_search_items` | Search by title/author/year |
| `zotero_semantic_search` | AI-powered topic search |
| `zotero_get_item_metadata` | Full metadata for an item |
| `zotero_get_item_fulltext` | Read entire paper text |
| `zotero_add_by_doi` | Add paper by DOI |
| `zotero_add_by_url` | Add paper by URL (arXiv, etc.) |
| `zotero_get_collections` | List all collections |
| `zotero_search_by_tag` | Filter by tags |
| `zotero_create_note` | Attach notes to items |
| `zotero_create_annotation` | Highlight PDF text |
| `zotero_get_annotations` | Read existing highlights |
| `zotero_update_item` | Edit metadata/tags |
| `zotero_manage_collections` | Organize items |

## Troubleshooting

**"Connection refused" on localhost:23119:**
- Zotero must be running (GUI or headless service)
- Check: `systemctl --user status zotero.service`

**"No items found" but library has papers:**
- Run `zotero-mcp update-db` to refresh the index
- Check Zotero sync is complete (no pending downloads)

**Slow startup (30s+):**
- Normal on first launch after reboot (building semantic index)
- Subsequent launches use cached index
