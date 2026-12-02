#!/bin/bash
# ==============================================================================
# LPS / UFRJ - 07_setup_tools.sh
# Debian 13 (Trixie) - Deploy / Update Bastion CLI Tools
# Installs all tools from files/tools/ to /usr/local/bin (mode 0755, root:root)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOLS_SRC_DIR="$WORK_DIR/files/tools"
TOOLS_DST_DIR="/usr/local/bin"

if [ -f "$WORK_DIR/config.env" ]; then
    # shellcheck disable=SC1091
    source "$WORK_DIR/config.env"
fi

ENABLE_2FA="${ENABLE_2FA:-true}"

echo "=============================================================================="
echo "🛠️  [Step 7/7] Installing / Updating Bastion CLI Tools"
echo "   Source Directory : $TOOLS_SRC_DIR"
echo "   Target Directory : $TOOLS_DST_DIR"
echo "=============================================================================="

if [ "$(id -u)" -ne 0 ]; then
    echo "❌ Error: This script must be run as root (or via sudo)." >&2
    exit 1
fi

if [ ! -d "$TOOLS_SRC_DIR" ]; then
    echo "❌ Error: Tools source directory not found: $TOOLS_SRC_DIR" >&2
    exit 1
fi

mkdir -p "$TOOLS_DST_DIR"

INSTALLED_COUNT=0
for tool_path in "$TOOLS_SRC_DIR"/*; do
    [ -f "$tool_path" ] || continue
    tool_name="$(basename "$tool_path")"
    case "$tool_name" in
        .*|README*|*.md)
            continue
            ;;
    esac

    if [ "$tool_name" = "set2fa" ] && [ "$ENABLE_2FA" != "true" ]; then
        echo "   ⏭️  Skipping set2fa (ENABLE_2FA=$ENABLE_2FA)"
        continue
    fi

    install -o root -g root -m 0755 "$tool_path" "$TOOLS_DST_DIR/$tool_name"
    echo "   + Installed: $TOOLS_DST_DIR/$tool_name (root:root 0755)"
    INSTALLED_COUNT=$((INSTALLED_COUNT + 1))
done

if [ -x "$TOOLS_DST_DIR/set2fa" ] && [ "$ENABLE_2FA" = "true" ]; then
    ln -sf "$TOOLS_DST_DIR/set2fa" "$TOOLS_DST_DIR/setup-2fa"
    echo "   + Linked   : $TOOLS_DST_DIR/setup-2fa -> set2fa"
fi

echo "✅ Successfully deployed $INSTALLED_COUNT tool(s) to $TOOLS_DST_DIR!"
