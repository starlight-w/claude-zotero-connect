#!/bin/bash
# Literature system health check
# Run: bash ~/.claude/skills/literature-system-setup/scripts/health-check.sh
set -uo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

pass() { echo -e "${GREEN}[PASS]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }

echo "=== Literature System Health Check ==="
echo ""

# 1. Zotero binary
if [ -x /opt/zotero/zotero ]; then
    pass "Zotero binary exists"
else
    fail "Zotero not installed at /opt/zotero/zotero"
fi

# 2. Zotero service
if systemctl --user is-active zotero.service &>/dev/null; then
    pass "Zotero service running"
else
    fail "Zotero service not running (systemctl --user start zotero.service)"
fi

# 3. Zotero API
if curl -s --max-time 5 http://localhost:23119/api/users/0/items?limit=1 &>/dev/null; then
    ITEMS=$(curl -s http://localhost:23119/api/users/0/items?limit=0 | python3 -c "import json,sys; print(len(json.load(sys.stdin)))" 2>/dev/null || echo "?")
    pass "Zotero API responding"
else
    fail "Zotero API not responding on localhost:23119"
fi

# 4. Bind mount
if mountpoint -q ~/knowledge-rag/documents/zotero-papers 2>/dev/null; then
    COUNT=$(ls ~/knowledge-rag/documents/zotero-papers 2>/dev/null | wc -l)
    pass "Bind mount active ($COUNT items visible)"
else
    fail "Bind mount not active (sudo mount --bind ~/Zotero/storage ~/knowledge-rag/documents/zotero-papers)"
fi

# 5. fstab persistence
if grep -q "zotero-papers" /etc/fstab 2>/dev/null; then
    pass "Bind mount in fstab (survives reboot)"
else
    warn "Bind mount NOT in fstab (will be lost on reboot)"
fi

# 6. knowledge-rag venv
if [ -x ~/knowledge-rag/venv/bin/knowledge-rag ]; then
    pass "knowledge-rag installed"
else
    fail "knowledge-rag not found at ~/knowledge-rag/venv/bin/knowledge-rag"
fi

# 7. Model cache
if [ -d ~/knowledge-rag/model_cache ] && [ "$(ls ~/knowledge-rag/model_cache 2>/dev/null | wc -l)" -gt 0 ]; then
    pass "Embedding model cached"
else
    warn "Model cache empty (first query will be slow)"
fi

# 8. zotero-mcp venv
if [ -x ~/zotero-mcp-venv/bin/zotero-mcp ]; then
    pass "zotero-mcp installed"
else
    fail "zotero-mcp not found at ~/zotero-mcp-venv/bin/zotero-mcp"
fi

# 9. Timer
if systemctl --user is-active knowledge-rag-reindex.timer &>/dev/null; then
    NEXT=$(systemctl --user show knowledge-rag-reindex.timer --property=NextElapseUSecRealtime --value 2>/dev/null | head -c 19)
    pass "Maintenance timer active (next: $NEXT)"
else
    fail "Maintenance timer not active (systemctl --user enable --now knowledge-rag-reindex.timer)"
fi

# 10. Linger
if loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
    pass "User linger enabled"
else
    fail "Linger not enabled (loginctl enable-linger $USER)"
fi

# 11. Memory
MEM_AVAIL=$(free -m | awk '/Mem:/ {print $7}')
if [ "$MEM_AVAIL" -gt 2048 ]; then
    pass "Available memory: ${MEM_AVAIL}MB"
elif [ "$MEM_AVAIL" -gt 1024 ]; then
    warn "Low memory: ${MEM_AVAIL}MB (embedding may be slow)"
else
    fail "Very low memory: ${MEM_AVAIL}MB (OOM risk during indexing)"
fi

# 12. Recent OOM kills
OOM_COUNT=$(dmesg 2>/dev/null | grep -ci "oom\|killed process" || echo 0)
if [ "$OOM_COUNT" -eq 0 ]; then
    pass "No OOM kills in dmesg"
else
    warn "$OOM_COUNT OOM-related messages in dmesg (check: dmesg | grep -i oom)"
fi

# 13. Exclude pattern
if grep -q "zotero-papers" ~/knowledge-rag/config.yaml 2>/dev/null; then
    pass "Exclude pattern configured (zotero-papers)"
else
    warn "No exclude pattern — knowledge-rag may double-index Zotero PDFs"
fi

echo ""
echo "=== Done ==="
