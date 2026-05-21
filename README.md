# claude-zotero-connect

A Claude Code skill that sets up Zotero 7 + two MCP servers on your local machine, so you can search your research papers by meaning (not just keywords) and manage your library without leaving the terminal.

The two servers do different things: zotero-mcp handles structured queries (author, year, tag, DOI) and library management (adding papers, organizing collections, annotating PDFs). knowledge-rag does full-text semantic search across all your PDFs using ChromaDB embeddings. Together they cover the gap that neither fills alone.

Everything runs locally. No cloud APIs, no subscriptions beyond what Zotero itself offers.

## What you get after setup

- Search papers by author, year, tag, DOI, or collection
- Ask natural-language questions like "papers about GaN HEMT breakdown voltage" and get results ranked by semantic similarity
- New PDFs from browser Connector, WebDAV sync, or manual import get indexed automatically within seconds
- Add papers by DOI or URL, organize into collections, annotate PDFs, export citations
- systemd services keep Zotero and the indexer running across reboots; a timer re-indexes every 30 minutes as a safety net

## Architecture

```
                    Claude Code
                   /           \
          zotero-mcp          knowledge-rag
     (metadata + management)  (full-text semantic search)
              |                     |
         Zotero 7 API         ChromaDB vector DB
              |                     |
         ~/Zotero/storage/ ──bind mount──> ~/knowledge-rag/documents/zotero-papers/
              |
         WebDAV / Zotero Sync
```

When to use which:

| You want to... | Use | Reason |
|----------------|-----|--------|
| Find papers by a specific author | zotero-mcp `search_items` | Structured metadata query |
| Find papers about a topic | zotero-mcp `semantic_search` | Searches abstracts and titles |
| Find which paper mentions a specific detail | knowledge-rag `search_knowledge` | Full-text search across PDFs |
| Search your manuals or course notes | knowledge-rag `search_knowledge` | Covers non-Zotero documents too |

## Requirements

- Linux with systemd (tested on RHEL 9; should work on Fedora, Ubuntu, Arch)
- Python 3.10+
- About 4 GB free RAM for the embedding model, ChromaDB, and Zotero combined
- sudo access for Zotero installation and bind mount
- A Zotero account if you want cloud sync (optional)

## Installation

### As a Claude Code skill

```bash
claude skill add --global starlight-w/claude-zotero-connect
```

Then tell Claude Code something like:

> "Set up a literature management system for my research papers"

It walks you through 7 phases interactively, adapting to your system.

### Manual setup

The `references/` directory has standalone guides for each phase:

1. `phase1-zotero.md` — Zotero 7 installation and first-launch config
2. `phase2-knowledge-rag.md` — knowledge-rag deployment, embedding model selection
3. `phase3-zotero-mcp.md` — zotero-mcp installation, semantic index build
4. `phase4-wiring.md` — Bind mount (why symlinks don't work with inotify)
5. `phase5-automation.md` — systemd services, timers, OOM protection
6. `phase6-claude-config.md` — MCP configuration for `~/.claude.json`

## Usage

```
# Find a paper you vaguely remember
> zotero_semantic_search("breakdown voltage in GaN power devices")

# Read its full text
> zotero_get_item_fulltext(item_key="ABCD1234")

# Search across ALL your PDFs for a specific detail
> search_knowledge("trap-assisted tunneling model parameters")

# Add a new paper by DOI
> zotero_add_by_doi(doi="10.1109/TED.2023.1234567")

# Organize
> zotero_create_collection(name="PhD Chapter 3")
> zotero_update_item(item_key="KEY", add_tags=["important", "to-read"])
```

## Health check

A diagnostic script checks all 13 components at once:

```bash
bash ~/.claude/skills/claude-zotero-connect/scripts/health-check.sh
```

Output looks like:
```
=== Literature System Health Check ===

[PASS] Zotero binary exists
[PASS] Zotero service running
[PASS] Zotero API responding
[PASS] Bind mount active (705 items visible)
[PASS] Bind mount in fstab (survives reboot)
[PASS] knowledge-rag installed
[PASS] Embedding model cached
[PASS] zotero-mcp installed
[PASS] Maintenance timer active (next: 2026-05-21 14:30)
[PASS] User linger enabled
[PASS] Available memory: 6234MB
[PASS] No OOM kills in dmesg
[PASS] Exclude pattern configured (zotero-papers)

=== Done ===
```

## Why these design choices

I ran this setup with 700+ papers on RHEL 9 for several months. Some decisions aren't obvious:

**Bind mount, not symlink.** inotify can't follow symlinks across filesystem boundaries. The file watchdog never sees new PDFs through a symlink. `mount --bind` makes the same directory appear at two paths, and inotify works on both.

**Two MCP servers, not one.** zotero-mcp is good at structured queries and library management but doesn't do full-text search. knowledge-rag is good at semantic retrieval across document content but knows nothing about Zotero metadata. Combining them covers both use cases without either being stretched beyond what it does well.

**Watchdog + timer.** The watchdog detects new files in real time (5-second debounce). The 30-minute systemd timer catches what the watchdog misses: bulk sync dumps, service restart gaps, inotify queue overflows.

**OOM protection.** Embedding models spike memory unpredictably. Without limits, a single indexing run can take down Zotero and ChromaDB with it. The system uses `MemoryMax=4G` on the maintenance service, `OOMScoreAdjust=-100` on Zotero (so the kernel kills other things first), `RestartPreventExitStatus=SIGKILL` (to avoid restart loops after OOM), oneshot execution (no concurrent indexing), and `Nice=10`.

**Proxy clearing.** If your system routes traffic through an HTTP proxy (common in universities and corporate networks), MCP servers trying to reach localhost will fail. All proxy variables get explicitly cleared in service files and MCP env config.

**Exclude pattern.** Without `exclude_patterns: ["zotero-papers"]` in knowledge-rag config, the maintenance timer double-indexes Zotero PDFs that zotero-mcp already handles through its own semantic search.

## Scripts

| Script | What it does |
|--------|-------------|
| `scripts/health-check.sh` | Checks 13 system components, reports PASS/FAIL/WARN |
| `scripts/generate-configs.sh` | Generates all config files for a given username in one shot |

## Troubleshooting

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| MCP disconnects randomly | OOM killer | Add `MemoryMax=4G` to maintenance service |
| knowledge-rag doesn't see new PDFs | Using symlink instead of bind mount | Switch to `mount --bind` |
| Timer runs but nothing happens | Proxy env vars leaking into service | Clear all proxy vars in service Environment |
| Zotero headless won't start | No DISPLAY variable set | Use `xvfb-run -a` fallback |
| Embedding model download fails | Proxy blocking the download | Set `FASTEMBED_CACHE_PATH`, clear proxy vars |
| "Collection not found" error | Concurrent ChromaDB access | Kill stale processes, add MemoryMax |

## Tested on

- RHEL 9 (x86_64), 16 GB RAM, 700+ papers
- Python 3.11, Zotero 7.0.x, knowledge-rag 0.3.x, zotero-mcp-server 0.8.x

## Credits

- [Zotero](https://www.zotero.org/) — reference manager
- [zotero-mcp](https://github.com/54yyyu/zotero-mcp) by 54yyyu — Zotero MCP server
- [knowledge-rag](https://github.com/AkshayKumarC132/knowledge-rag) — local semantic search MCP server
- [Claude Code](https://docs.anthropic.com/en/docs/claude-code) — Anthropic's CLI

## License

MIT
