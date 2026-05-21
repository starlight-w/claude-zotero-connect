# Phase 4: Wiring (Bind Mount + Watchdog Configuration)

## Why Bind Mount (Not Symlink)

knowledge-rag uses inotify (via Python's `watchdog` library) to detect new files. **inotify does not follow symlinks across filesystem boundaries.** A symlink from `~/knowledge-rag/documents/zotero-papers` → `~/Zotero/storage` would mean the watchdog never sees new PDFs.

A bind mount makes the same directory appear at two paths in the filesystem, and inotify works correctly on both.

## Setup Bind Mount

### Create mount point

```bash
mkdir -p ~/knowledge-rag/documents/zotero-papers
```

### Mount (immediate, temporary)

```bash
sudo mount --bind ~/Zotero/storage ~/knowledge-rag/documents/zotero-papers
```

### Persist in fstab (survives reboot)

Generate `/tmp/setup-bind-mount.sh`:

```bash
#!/bin/bash
set -e

MOUNT_SRC="/home/$SUDO_USER/Zotero/storage"
MOUNT_DST="/home/$SUDO_USER/knowledge-rag/documents/zotero-papers"

# Backup fstab
cp /etc/fstab /etc/fstab.bak.$(date +%s)

# Check if already in fstab
if grep -q "zotero-papers" /etc/fstab; then
    echo "Already in fstab, skipping"
else
    echo "$MOUNT_SRC $MOUNT_DST none bind,nofail 0 0" >> /etc/fstab
    echo "Added to /etc/fstab"
fi

# Mount if not already mounted
if ! mountpoint -q "$MOUNT_DST"; then
    mount --bind "$MOUNT_SRC" "$MOUNT_DST"
    echo "Mounted"
else
    echo "Already mounted"
fi

# Verify
echo "Verification:"
mount | grep zotero-papers
echo "Files visible: $(ls "$MOUNT_DST" | wc -l) directories"
```

Tell user: `!sudo bash /tmp/setup-bind-mount.sh`

### Key fstab options

- `bind` — bind mount type
- `nofail` — don't block boot if source doesn't exist yet (e.g., encrypted home not yet unlocked)

## Watchdog Exclude Configuration

**Critical:** knowledge-rag's watchdog monitors ALL subdirectories. Without an exclude pattern, it would try to index Zotero PDFs into its own database — but we want zotero-mcp to handle those via its own semantic search.

In `~/knowledge-rag/config.yaml`:

```yaml
documents:
  exclude_patterns:
    - "zotero-papers"
```

This tells the watchdog to ignore file events in paths containing "zotero-papers".

### How the exclude works in code

The watchdog's `on_created`/`on_modified`/`on_deleted` handlers check:

```python
def _is_excluded(self, path: str) -> bool:
    for pattern in self._exclude_patterns:
        if pattern in path:
            return True
    return False
```

Simple substring match — if the path contains "zotero-papers", skip it.

## When to NOT Exclude

If you want knowledge-rag to ALSO index Zotero PDFs (for unified cross-collection search), remove the exclude pattern. But be aware:
- Double indexing: same content in both zotero-mcp and knowledge-rag semantic search
- Longer maintenance timer runs
- Higher memory usage during indexing

The recommended setup keeps them separate: use zotero-mcp for literature-specific search (with metadata context), use knowledge-rag for everything else (manuals, course materials, etc.).

## Verification

```bash
# Bind mount is active
mountpoint ~/knowledge-rag/documents/zotero-papers && echo "OK"

# Files are visible through the mount
ls ~/knowledge-rag/documents/zotero-papers | head -5

# Persisted in fstab
grep zotero-papers /etc/fstab

# Watchdog exclude is configured
grep -A2 "exclude_patterns" ~/knowledge-rag/config.yaml
```

## Reboot Test

After configuring fstab, verify it survives reboot:

```bash
sudo systemctl reboot
# After reboot:
mountpoint ~/knowledge-rag/documents/zotero-papers
```
