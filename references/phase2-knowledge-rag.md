# Phase 2: knowledge-rag Deployment

## Overview

knowledge-rag is a local MCP server providing semantic search over documents using ChromaDB + FastEmbed embeddings. It supports hybrid retrieval (vector + keyword) with a reranker.

## Installation

```bash
# Create project directory
mkdir -p ~/knowledge-rag/documents
cd ~/knowledge-rag

# Create venv with system Python 3.10+
python3 -m venv venv
source venv/bin/activate

# Install
pip install knowledge-rag

# Create model cache directory (prevents re-download on reboot)
mkdir -p ~/knowledge-rag/model_cache
```

## Configuration

Create `~/knowledge-rag/config.yaml`:

```yaml
# knowledge-rag config
# BASE_DIR: ~/knowledge-rag/

models:
  embedding:
    # Multilingual (recommended for mixed-language libraries):
    model: sentence-transformers/paraphrase-multilingual-mpnet-base-v2
    dimensions: 768
    gpu: false  # Set true if CUDA available
  reranker:
    model: Xenova/ms-marco-MiniLM-L-6-v2

chunking:
  chunk_size: 1000
  chunk_overlap: 200

documents:
  # CRITICAL: exclude zotero-papers from knowledge-rag indexing
  # zotero-mcp handles its own semantic search over Zotero items
  # Without this, the maintenance timer would double-index everything
  exclude_patterns:
    - "zotero-papers"

search:
  hybrid_alpha: 0.4  # 0=pure keyword, 1=pure vector
  max_results: 8
```

### Model Selection Guide

| Model | Languages | Dimensions | Speed | Quality |
|-------|-----------|-----------|-------|---------|
| `paraphrase-multilingual-mpnet-base-v2` | 50+ languages | 768 | Medium | High |
| `all-MiniLM-L6-v2` | English only | 384 | Fast | Good |
| `bge-base-en-v1.5` | English only | 768 | Medium | High |

For mixed Chinese/English libraries, use the multilingual model.

### GPU Acceleration

If NVIDIA GPU with CUDA is available:
```yaml
models:
  embedding:
    gpu: true
```

This gives ~10x speedup for initial indexing. Not needed for incremental updates.

## Document Organization

```
~/knowledge-rag/documents/
├── zotero-papers/          # ← bind mount from ~/Zotero/storage/ (Phase 4)
├── manuals/                # Optional: software documentation
├── course-materials/       # Optional: lecture notes, textbooks
└── other/                  # Optional: any other PDFs
```

Add documents to any subdirectory. The watchdog monitors all directories recursively.

## Pre-download Embedding Model

This prevents the first query from taking 2+ minutes to download:

```bash
cd ~/knowledge-rag
FASTEMBED_CACHE_PATH=~/knowledge-rag/model_cache \
  venv/bin/python -c "
from fastembed import TextEmbedding
TextEmbedding(model_name='sentence-transformers/paraphrase-multilingual-mpnet-base-v2',
              cache_dir='model_cache')
print('Model cached successfully')
"
```

## Initial Index

After adding documents (or after Phase 4 bind mount):

```bash
cd ~/knowledge-rag
FASTEMBED_CACHE_PATH=~/knowledge-rag/model_cache \
HTTP_PROXY="" HTTPS_PROXY="" http_proxy="" https_proxy="" ALL_PROXY="" all_proxy="" \
  venv/bin/python -c "
from mcp_server.server import KnowledgeOrchestrator
orch = KnowledgeOrchestrator()
stats = orch.index_all(force=True)
print(f'Indexed: {stats}')
"
```

Expected time: ~1 minute per 100 PDFs on CPU, ~6 seconds per 100 on GPU.

## Verification

```bash
# Check ChromaDB has data
cd ~/knowledge-rag
FASTEMBED_CACHE_PATH=~/knowledge-rag/model_cache \
  venv/bin/python -c "
from mcp_server.server import KnowledgeOrchestrator
orch = KnowledgeOrchestrator()
result = orch.query('test query', n_results=3)
print(f'Results: {len(result)} items')
for r in result:
    print(f'  - {r.get(\"source\", \"unknown\")[:60]}')
"
```

## Supported File Formats

PDF, EPUB, TXT, MD, DOCX, HTML — configured in the package defaults. PDFs without a text layer (scanned images) will produce empty chunks; OCR integration is not built-in.
