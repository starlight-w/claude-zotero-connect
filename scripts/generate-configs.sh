#!/bin/bash
# Generate all configuration files for the literature system
# Usage: bash generate-configs.sh [USERNAME]
# This script creates config files but does NOT install anything or require sudo.
set -euo pipefail

USER_NAME="${1:-$USER}"
HOME_DIR="/home/$USER_NAME"

echo "Generating configs for user: $USER_NAME (home: $HOME_DIR)"
echo ""

# 1. knowledge-rag config
mkdir -p "$HOME_DIR/knowledge-rag"
cat > "$HOME_DIR/knowledge-rag/config.yaml" << 'EOF'
models:
  embedding:
    model: sentence-transformers/paraphrase-multilingual-mpnet-base-v2
    dimensions: 768
    gpu: false
  reranker:
    model: Xenova/ms-marco-MiniLM-L-6-v2

chunking:
  chunk_size: 1000
  chunk_overlap: 200

documents:
  exclude_patterns:
    - "zotero-papers"

search:
  hybrid_alpha: 0.4
  max_results: 8
EOF
echo "[OK] ~/knowledge-rag/config.yaml"

# 2. Zotero systemd service
mkdir -p "$HOME_DIR/.config/systemd/user"
cat > "$HOME_DIR/.config/systemd/user/zotero.service" << EOF
[Unit]
Description=Zotero (literature manager, background sync)
After=graphical-session.target

[Service]
Type=simple
ExecStart=/bin/bash -c 'if [ -n "\$DISPLAY" ] || [ -n "\$WAYLAND_DISPLAY" ]; then exec /opt/zotero/zotero --headless; else exec /usr/bin/xvfb-run -a /opt/zotero/zotero --headless; fi'
Restart=on-failure
RestartSec=30
RestartPreventExitStatus=SIGKILL
Environment=DISPLAY=:0
OOMScoreAdjust=-100

[Install]
WantedBy=default.target
EOF
echo "[OK] ~/.config/systemd/user/zotero.service"

# 3. Maintenance timer
cat > "$HOME_DIR/.config/systemd/user/knowledge-rag-reindex.timer" << 'EOF'
[Unit]
Description=Trigger knowledge systems maintenance every 30 minutes

[Timer]
OnBootSec=5min
OnUnitActiveSec=30min
Persistent=true

[Install]
WantedBy=timers.target
EOF
echo "[OK] ~/.config/systemd/user/knowledge-rag-reindex.timer"

# 4. Maintenance service
cat > "$HOME_DIR/.config/systemd/user/knowledge-rag-reindex.service" << EOF
[Unit]
Description=Knowledge systems periodic maintenance (knowledge-rag + zotero-mcp)

[Service]
Type=oneshot
ExecStart=$HOME_DIR/.local/bin/knowledge-maintenance.sh
Environment=FASTEMBED_CACHE_PATH=$HOME_DIR/knowledge-rag/model_cache
Environment=HTTP_PROXY=
Environment=HTTPS_PROXY=
Environment=http_proxy=
Environment=https_proxy=
Environment=ALL_PROXY=
Environment=all_proxy=
Nice=10
MemoryMax=4G
TimeoutStartSec=300
EOF
echo "[OK] ~/.config/systemd/user/knowledge-rag-reindex.service"

# 5. Maintenance script
mkdir -p "$HOME_DIR/.local/bin"
cat > "$HOME_DIR/.local/bin/knowledge-maintenance.sh" << EOF
#!/bin/bash
set -euo pipefail

export FASTEMBED_CACHE_PATH=$HOME_DIR/knowledge-rag/model_cache
export HTTP_PROXY="" HTTPS_PROXY="" http_proxy="" https_proxy="" ALL_PROXY="" all_proxy=""

echo "[\$(date)] Starting periodic maintenance"

# 1. knowledge-rag incremental reindex
cd $HOME_DIR/knowledge-rag
$HOME_DIR/knowledge-rag/venv/bin/python -c "
from mcp_server.server import KnowledgeOrchestrator
orch = KnowledgeOrchestrator()
stats = orch.index_all(force=False)
changed = stats.get('indexed', 0) + stats.get('updated', 0) + stats.get('deleted', 0)
if changed > 0:
    print(f'  knowledge-rag: {stats[\"indexed\"]} new, {stats[\"updated\"]} updated, {stats[\"deleted\"]} deleted')
else:
    print('  knowledge-rag: no changes')
" 2>&1 | grep -v "^\[INFO\]\|UserWarning\|self._model"

# 2. zotero-mcp incremental DB update
$HOME_DIR/zotero-mcp-venv/bin/zotero-mcp update-db 2>&1 | tail -3

echo "[\$(date)] Maintenance complete"
EOF
chmod +x "$HOME_DIR/.local/bin/knowledge-maintenance.sh"
echo "[OK] ~/.local/bin/knowledge-maintenance.sh"

# 6. zotero-mcp config
mkdir -p "$HOME_DIR/.config/zotero-mcp"
cat > "$HOME_DIR/.config/zotero-mcp/config.json" << 'EOF'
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
EOF
echo "[OK] ~/.config/zotero-mcp/config.json"

echo ""
echo "=== All configs generated ==="
echo ""
echo "Next steps:"
echo "  1. Install Zotero:  sudo bash /tmp/install-zotero.sh"
echo "  2. Install knowledge-rag:  cd ~/knowledge-rag && python3 -m venv venv && venv/bin/pip install knowledge-rag"
echo "  3. Install zotero-mcp:  python3 -m venv ~/zotero-mcp-venv && ~/zotero-mcp-venv/bin/pip install zotero-mcp-server"
echo "  4. Setup bind mount:  sudo bash /tmp/setup-bind-mount.sh"
echo "  5. Enable services:  systemctl --user daemon-reload && systemctl --user enable --now zotero.service knowledge-rag-reindex.timer"
echo "  6. Enable linger:  loginctl enable-linger \$USER"
echo "  7. Add MCP config to ~/.claude.json"
