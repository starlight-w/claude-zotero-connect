# Phase 6: Claude Code MCP Configuration

## Configuration File

Add both MCP servers to `~/.claude.json` (global) or `.claude/settings.json` (project-level):

```json
{
  "mcpServers": {
    "knowledge-rag": {
      "type": "stdio",
      "command": "/home/USER/knowledge-rag/venv/bin/knowledge-rag",
      "args": [],
      "env": {
        "HTTP_PROXY": "",
        "HTTPS_PROXY": "",
        "http_proxy": "",
        "https_proxy": "",
        "ALL_PROXY": "",
        "all_proxy": "",
        "FASTEMBED_CACHE_PATH": "/home/USER/knowledge-rag/model_cache"
      }
    },
    "zotero-mcp": {
      "type": "stdio",
      "command": "/home/USER/zotero-mcp-venv/bin/zotero-mcp",
      "args": ["serve"],
      "env": {
        "ZOTERO_LOCAL": "true",
        "HTTP_PROXY": "",
        "HTTPS_PROXY": "",
        "http_proxy": "",
        "https_proxy": "",
        "ALL_PROXY": "",
        "all_proxy": ""
      }
    }
  }
}
```

Replace `USER` with actual username. Use absolute paths (no `~` expansion in JSON).

## Environment Variables Explained

| Variable | Value | Why |
|----------|-------|-----|
| `HTTP_PROXY=""` | Empty string | Clears inherited proxy; MCP connects to localhost |
| `FASTEMBED_CACHE_PATH` | Absolute path | Prevents model re-download; uses persistent cache |
| `ZOTERO_LOCAL="true"` | String "true" | Tells zotero-mcp to use local API (port 23119) |

**Critical:** If the user's shell sets proxy variables (common in corporate/academic environments), these MUST be cleared. Otherwise:
- knowledge-rag tries to reach ChromaDB through the proxy → connection refused
- zotero-mcp tries to reach Zotero API through the proxy → timeout

## Restart Claude Code

After modifying `~/.claude.json`, restart Claude Code for MCP changes to take effect:
- CLI: exit and re-enter
- Desktop app: close and reopen
- VS Code extension: reload window

## Verify MCP Connection

After restart, both servers should appear in `/mcp` status. Test with:

```
# knowledge-rag
search_knowledge("any topic in your documents")

# zotero-mcp
zotero_search_items(query="any author name")
zotero_semantic_search(query="any research topic")
```

## Usage Patterns

### Finding a paper you vaguely remember

```
# By topic (semantic)
zotero_semantic_search(query="breakdown voltage in GaN power devices")

# By author
zotero_search_items(query="Meneghesso 2021")

# By tag
zotero_search_by_tag(tag=["radiation hardening"])
```

### Deep-reading a paper's content

```
# Get full text (warning: large, 10K+ tokens)
zotero_get_item_fulltext(item_key="ABCD1234")

# Or search within all papers via knowledge-rag
search_knowledge("specific technical detail you're looking for")
```

### Adding new papers

```
# By DOI
zotero_add_by_doi(doi="10.1109/TED.2023.1234567")

# By URL (arXiv, publisher pages)
zotero_add_by_url(url="https://arxiv.org/abs/2301.12345")
```

### Managing your library

```
# Create a collection for a project
zotero_create_collection(name="PhD Chapter 3")

# Tag papers
zotero_update_item(item_key="KEY", add_tags=["to-read", "important"])

# Annotate a PDF
zotero_create_annotation(attachment_key="KEY", page=5, text="key finding here", comment="Contradicts Smith 2020")
```

## Complementary Search Strategy

| Need | Use | Why |
|------|-----|-----|
| "Papers by Author X" | zotero-mcp `search_items` | Structured metadata search |
| "Papers about topic Y" | zotero-mcp `semantic_search` | Searches abstracts + titles |
| "Which paper mentions detail Z" | knowledge-rag `search_knowledge` | Full-text search across all PDFs |
| "Find in my manuals/docs" | knowledge-rag `search_knowledge` | Covers non-Zotero documents too |

## Permissions

Add to `.claude/settings.json` to reduce permission prompts:

```json
{
  "permissions": {
    "allow": [
      "mcp__knowledge-rag__search_knowledge",
      "mcp__knowledge-rag__list_documents",
      "mcp__zotero-mcp__zotero_search_items",
      "mcp__zotero-mcp__zotero_semantic_search",
      "mcp__zotero-mcp__zotero_get_item_metadata",
      "mcp__zotero-mcp__zotero_get_collections"
    ]
  }
}
```
