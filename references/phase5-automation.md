# Phase 5: Automation & Resilience

## systemd User Services

All services run as the user (no root), managed by `systemctl --user`.

### Enable Linger (CRITICAL)

Without linger, user services die when the user logs out:

```bash
loginctl enable-linger $USER
```

Verify: `loginctl show-user $USER | grep Linger`

### Zotero Background Service

`~/.config/systemd/user/zotero.service`:

```ini
[Unit]
Description=Zotero (literature manager, background sync)
After=graphical-session.target

[Service]
Type=simple
ExecStart=/bin/bash -c 'if [ -n "$DISPLAY" ] || [ -n "$WAYLAND_DISPLAY" ]; then exec /opt/zotero/zotero --headless; else exec /usr/bin/xvfb-run -a /opt/zotero/zotero --headless; fi'
Restart=on-failure
RestartSec=30
RestartPreventExitStatus=SIGKILL
Environment=DISPLAY=:0
OOMScoreAdjust=-100

[Install]
WantedBy=default.target
```

**Design decisions:**
- `RestartPreventExitStatus=SIGKILL` — OOM killer sends SIGKILL; without this, systemd would restart-loop a process that keeps getting OOM-killed
- `OOMScoreAdjust=-100` — makes Zotero less likely to be OOM-killed (it's critical for the API)
- DISPLAY fallback — tries native display first, falls back to xvfb for headless/SSH scenarios
- `--headless` — Zotero 7 supports headless mode (no GUI window, just sync + API)

**Note:** `xvfb-run` requires `xorg-x11-server-Xvfb` (RHEL/Fedora) or `xvfb` (Debian/Ubuntu). Only needed if running without a display server.

### Maintenance Timer

`~/.config/systemd/user/knowledge-rag-reindex.timer`:

```ini
[Unit]
Description=Trigger knowledge systems maintenance every 30 minutes

[Timer]
OnBootSec=5min
OnUnitActiveSec=30min
Persistent=true

[Install]
WantedBy=timers.target
```

`~/.config/systemd/user/knowledge-rag-reindex.service`:

```ini
[Unit]
Description=Knowledge systems periodic maintenance (knowledge-rag + zotero-mcp)

[Service]
Type=oneshot
ExecStart=/home/USER/.local/bin/knowledge-maintenance.sh
Environment=FASTEMBED_CACHE_PATH=/home/USER/knowledge-rag/model_cache
Environment=HTTP_PROXY=
Environment=HTTPS_PROXY=
Environment=http_proxy=
Environment=https_proxy=
Environment=ALL_PROXY=
Environment=all_proxy=
Nice=10
MemoryMax=4G
TimeoutStartSec=300
```

Replace `USER` with actual username.

**Design decisions:**
- `MemoryMax=4G` — hard cap prevents runaway memory from embedding model; if exceeded, systemd kills the process cleanly (not OOM killer)
- `Nice=10` — lower priority so it doesn't compete with interactive work
- `TimeoutStartSec=300` — 5 minute timeout for the oneshot; prevents hung processes
- `Persistent=true` on timer — if system was off when timer should have fired, run immediately on next boot
- Proxy vars cleared — prevents local ChromaDB/Zotero connections from going through proxy

### Maintenance Script

`~/.local/bin/knowledge-maintenance.sh`:

```bash
#!/bin/bash
# Periodic maintenance for knowledge-rag + zotero-mcp
# Called by systemd timer every 30 minutes
set -euo pipefail

export FASTEMBED_CACHE_PATH=/home/USER/knowledge-rag/model_cache
export HTTP_PROXY="" HTTPS_PROXY="" http_proxy="" https_proxy="" ALL_PROXY="" all_proxy=""

echo "[$(date)] Starting periodic maintenance"

# 1. knowledge-rag incremental reindex
cd /home/USER/knowledge-rag
/home/USER/knowledge-rag/venv/bin/python -c "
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
/home/USER/zotero-mcp-venv/bin/zotero-mcp update-db 2>&1 | tail -3

echo "[$(date)] Maintenance complete"
```

Make executable: `chmod +x ~/.local/bin/knowledge-maintenance.sh`

## Enable All Services

```bash
# Reload after creating/editing unit files
systemctl --user daemon-reload

# Enable and start
systemctl --user enable --now zotero.service
systemctl --user enable --now knowledge-rag-reindex.timer
```

## OOM Protection Strategy

The embedding model (FastEmbed/ONNX) can spike memory during indexing. Combined with Zotero and ChromaDB, total usage can exceed available RAM if multiple processes run concurrently.

**Layered defense:**

1. `MemoryMax=4G` on maintenance service — hard systemd cgroup limit
2. `OOMScoreAdjust=-100` on Zotero — protects the critical API daemon
3. `RestartPreventExitStatus=SIGKILL` — prevents restart loops after OOM
4. Timer (not concurrent) — oneshot service means only one maintenance run at a time
5. `Nice=10` — reduces CPU priority, indirectly reduces memory pressure from parallel work

## Post-Reboot Checklist

After a reboot, these should all be automatic:

| Component | Mechanism | Verify |
|-----------|-----------|--------|
| Bind mount | fstab `nofail` | `mountpoint ~/knowledge-rag/documents/zotero-papers` |
| Zotero daemon | systemd `WantedBy=default.target` | `systemctl --user status zotero` |
| Maintenance timer | systemd `WantedBy=timers.target` | `systemctl --user list-timers` |
| User linger | `loginctl enable-linger` | `loginctl show-user $USER \| grep Linger` |
| Model cache | `FASTEMBED_CACHE_PATH` | `ls ~/knowledge-rag/model_cache/` |

## Monitoring

Check maintenance history:

```bash
# Last 5 timer runs
journalctl --user -u knowledge-rag-reindex.service --since "3 hours ago" --no-pager

# Zotero service health
journalctl --user -u zotero.service --since "1 hour ago" --no-pager | tail -20

# Any OOM events
dmesg | grep -i "oom\|killed" | tail -5
```
