---
name: claude-zotero-connect
description: Set up a complete literature management and semantic search system using Zotero + zotero-mcp + knowledge-rag as dual MCP servers for Claude Code. Use this skill when users want to build a personal research library with full-text semantic search over PDFs, metadata search by author/year/tag, automated indexing of new papers, and integration with Claude Code's MCP ecosystem. Covers Zotero installation, zotero-mcp setup, knowledge-rag deployment, bind mount wiring, systemd automation, OOM protection, and post-reboot resilience. Also use when users ask about setting up PDF search, literature management, or research paper indexing for Claude Code.
---

# Literature System Setup

Build a dual-MCP literature management system: **zotero-mcp** for metadata/management + **knowledge-rag** for full-text semantic search, both wired into Claude Code.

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

**Why two MCPs instead of one:**
- zotero-mcp: search by author/year/tag/DOI, add papers, manage collections, create annotations, export citations — things that need structured metadata
- knowledge-rag: "find papers about GaN HEMT breakdown voltage" — semantic search across full PDF text, hybrid retrieval with reranker, works across all document types

**Automatic sync flow:**
1. PDF arrives (browser Connector / WebDAV / manual import) → Zotero stores in `~/Zotero/storage/XXXXXXXX/`
2. Bind mount exposes files to knowledge-rag at `~/knowledge-rag/documents/zotero-papers/`
3. knowledge-rag watchdog detects new file (5s debounce) → incremental index
4. Systemd timer (30min) catches anything watchdog missed
5. zotero-mcp auto-updates its semantic index on startup

## Prerequisites

Before starting, confirm with the user:
- [ ] Linux system with systemd (RHEL/Fedora/Ubuntu/Arch)
- [ ] Python 3.10+ available
- [ ] ~4GB RAM available for embedding models
- [ ] sudo access (for Zotero install + bind mount)
- [ ] Existing Zotero account (optional but recommended for sync)

## Implementation Steps

Execute these in order. Each step has verification criteria — don't proceed until verified.

### Phase 1: Zotero Installation

Read `references/phase1-zotero.md` for the complete installation procedure.

Key decisions to confirm with user:
- Zotero sync method: WebDAV vs Zotero Storage (free 300MB) vs local-only
- Whether to run Zotero headless (background sync) or GUI-only

### Phase 2: knowledge-rag Deployment

Read `references/phase2-knowledge-rag.md` for setup details.

Key decisions:
- Embedding model: `paraphrase-multilingual-mpnet-base-v2` (multilingual, recommended) vs `all-MiniLM-L6-v2` (English-only, faster)
- GPU acceleration: if CUDA available, enable for 10x faster indexing
- Additional document directories beyond Zotero (e.g., course materials, manuals)

### Phase 3: zotero-mcp Installation

Read `references/phase3-zotero-mcp.md` for setup details.

### Phase 4: Wiring (Bind Mount + Watchdog)

Read `references/phase4-wiring.md` for the critical integration step.

### Phase 5: Automation & Resilience

Read `references/phase5-automation.md` for systemd services, timers, and OOM protection.

### Phase 6: Claude Code Integration

Read `references/phase6-claude-config.md` for MCP configuration.

### Phase 7: Verification

Run the full verification checklist:

```bash
# 1. Zotero API responding
curl -s http://localhost:23119/api/users/0/items?limit=1 | head -c 200

# 2. Bind mount active
mount | grep zotero-papers

# 3. knowledge-rag has indexed documents
# (use MCP tool: search_knowledge("test query"))

# 4. zotero-mcp responds
# (use MCP tool: zotero_search_items(query="test"))

# 5. Timer active
systemctl --user status knowledge-rag-reindex.timer

# 6. Zotero service running
systemctl --user status zotero.service

# 7. Memory usage acceptable
free -h
```

## Troubleshooting

### Common Issues

| Symptom | Cause | Fix |
|---------|-------|-----|
| MCP disconnects randomly | OOM killer | Add `MemoryMax=4G` to maintenance service, `OOMScoreAdjust=-100` to critical services |
| knowledge-rag doesn't see new PDFs | Symlink instead of bind mount | inotify doesn't traverse symlinks; use `mount --bind` |
| Watchdog indexes Zotero PDFs into wrong category | Missing exclude pattern | Add `"zotero-papers"` to `config.yaml` exclude_patterns |
| Timer runs but nothing happens | Proxy env leaking | Clear all proxy vars in service Environment |
| ChromaDB "collection not found" | Concurrent processes | Kill stale processes, add MemoryMax to prevent OOM cascade |
| Zotero headless won't start | No DISPLAY | Use `xvfb-run -a` fallback or set `Environment=DISPLAY=:0` |
| Embedding model download fails | Proxy blocking | Set `FASTEMBED_CACHE_PATH`, clear proxy vars |
| "sentaurus MCP disconnecting" | Actually knowledge-rag OOM-killed | Check `dmesg | grep -i oom`, fix memory limits |

### Diagnostic Commands

```bash
# Check what's eating memory
ps aux --sort=-%mem | head -10

# Check OOM kills
dmesg | grep -i "oom\|killed" | tail -10

# Check systemd service logs
journalctl --user -u knowledge-rag-reindex.service --since "1 hour ago"
journalctl --user -u zotero.service --since "1 hour ago"

# Verify bind mount survives reboot
grep zotero /etc/fstab

# Check inotify limits (need > number of Zotero subdirs)
cat /proc/sys/fs/inotify/max_user_watches
```

## Critical Lessons (from production experience)

1. **Bind mount, not symlink** — inotify (used by watchdog) cannot follow symlinks across mount points. Only `mount --bind` works for real-time detection.

2. **Exclude patterns prevent circular indexing** — Without `exclude_patterns: ["zotero-papers"]` in knowledge-rag config, the maintenance timer would re-index Zotero PDFs that are already handled by zotero-mcp's own semantic search.

3. **OOM is the #1 killer** — Embedding models + ChromaDB + Zotero can spike to 20GB+ if concurrent processes run. Always set `MemoryMax` on oneshot services and `OOMScoreAdjust=-100` on critical daemons.

4. **Proxy vars poison local connections** — If the system uses a proxy, MCP servers connecting to localhost will fail. Always clear `HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY` and lowercase variants in service files and MCP env config.

5. **Model cache path must be explicit** — FastEmbed downloads models to a temp dir by default. Set `FASTEMBED_CACHE_PATH` to a persistent location so models survive reboots without re-download.

6. **systemd linger is required** — Without `loginctl enable-linger $USER`, user services die on logout. This is the most commonly forgotten step.

7. **Timer as safety net, not primary mechanism** — The watchdog handles real-time detection; the 30-min timer catches edge cases (bulk sync, service restart gaps, inotify overflow).

8. **`RestartPreventExitStatus=SIGKILL`** — Prevents systemd from restart-looping a service that was OOM-killed (which exits via SIGKILL).
