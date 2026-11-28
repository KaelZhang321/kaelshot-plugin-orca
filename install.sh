#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ID="com.kaelzhang.kaelshot.plugin.orca"
PLUGINS_DIR="$HOME/Library/Application Support/com.kaelzhang.kaelshot/plugins"
TARGET_DIR="$PLUGINS_DIR/$PLUGIN_ID"

mkdir -p "$PLUGINS_DIR"
rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR"

cp "$SCRIPT_DIR/manifest.json" "$TARGET_DIR/manifest.json"
cp "$SCRIPT_DIR/run.sh" "$TARGET_DIR/run.sh"
chmod +x "$TARGET_DIR/run.sh"

echo "Installed '$PLUGIN_ID' into:"
echo "  $TARGET_DIR"
echo "Open kaelShot -> Settings -> Plugins and click Refresh."
