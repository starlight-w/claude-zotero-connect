# Phase 1: Zotero 7 Installation

## Install Script

Generate `/tmp/install-zotero.sh` for the user to run with sudo:

```bash
#!/bin/bash
set -e

echo "=== Installing Zotero 7 ==="

# Download latest stable
cd /tmp
wget -q "https://www.zotero.org/download/client/dl?channel=release&platform=linux-x86_64" -O zotero.tar.bz2

# Install to /opt
mkdir -p /opt/zotero
tar -xjf zotero.tar.bz2 -C /opt/zotero --strip-components=1
ln -sf /opt/zotero/zotero /usr/local/bin/zotero

# Cleanup
rm -f zotero.tar.bz2

# Verify
echo "Installed: $(/opt/zotero/zotero --version 2>/dev/null || echo 'version check requires display')"
echo "Binary: /opt/zotero/zotero"
echo "Symlink: /usr/local/bin/zotero"
```

Tell user: `!sudo bash /tmp/install-zotero.sh`

## Desktop Entry (no sudo needed)

```bash
mkdir -p ~/.local/share/applications
cat > ~/.local/share/applications/zotero.desktop << 'EOF'
[Desktop Entry]
Name=Zotero
Comment=Open-source reference manager
Exec=/opt/zotero/zotero %u
Icon=/opt/zotero/chrome/icons/default/default256.png
Type=Application
Terminal=false
Categories=Office;Education;Science;
MimeType=x-scheme-handler/zotero;
StartupWMClass=Zotero
EOF
```

## First Launch Configuration

The user must launch Zotero GUI once to configure:

1. **Account login** — Edit → Settings → Sync → Sign in
2. **Sync method** — Choose one:
   - **Zotero Storage** (free 300MB, paid plans for more): simplest, just sign in
   - **WebDAV** (e.g., infiniCLOUD, Nextcloud): Edit → Settings → Sync → File Syncing → WebDAV
   - **Local only**: uncheck "Sync attachment files"
3. **Wait for initial sync** — Status bar shows progress. For large libraries (500+ items), this may take 5-30 minutes.
4. **Verify** — Check `~/Zotero/storage/` has subdirectories with PDFs

## Browser Connector

Recommend user install Zotero Connector for their browser:
- Firefox: https://www.zotero.org/download/connectors
- Chrome: Chrome Web Store → "Zotero Connector"

The connector saves papers directly to Zotero with metadata + PDF.

## Verification Criteria

```bash
# Zotero binary exists
test -x /opt/zotero/zotero && echo "OK: binary"

# Storage directory has content (after first sync)
ls ~/Zotero/storage/ | head -5 && echo "OK: storage has items"

# Count items
echo "Items: $(ls ~/Zotero/storage/ | wc -l)"
```
