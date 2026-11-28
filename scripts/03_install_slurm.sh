#!/bin/bash
# ==============================================================================
# LPS / UFRJ - 03_install_slurm.sh
# Debian 13 (Trixie) - SLURM Client, Munge Key Sync & sjstat Setup
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

if [ -f "$WORK_DIR/config.env" ]; then
    # shellcheck disable=SC1091
    source "$WORK_DIR/config.env"
fi

SLURM_BUILD_DIR="${SLURM_BUILD_DIR:-/mnt/market_place/slurm_build}"
SLURM_VERSION="${SLURM_VERSION:-24.11.1}"
SLURM_SRC_DIR="${SLURM_SRC_DIR:-${SLURM_BUILD_DIR}/slurm-${SLURM_VERSION}}"

echo "=============================================================================="
echo "⚡ [Step 3/5] Installing SLURM Client & Munge Authentication (Debian 13)"
echo "   Build Directory : $SLURM_BUILD_DIR"
echo "   SLURM Version   : $SLURM_VERSION"
echo "   Source Directory: $SLURM_SRC_DIR"
echo "=============================================================================="

export DEBIAN_FRONTEND=noninteractive

# 1. Install Munge
echo "🔐 Installing Munge packages..."
apt-get update -y
apt-get install -y munge libmunge-dev libmunge2

# Synchronize munge key from NFS storage if present
if [ -f "$SLURM_BUILD_DIR/munge.key" ]; then
    echo "🔑 Copying munge.key from $SLURM_BUILD_DIR..."
    cp "$SLURM_BUILD_DIR/munge.key" /etc/munge/munge.key
    chown munge:munge /etc/munge/munge.key
    chmod 400 /etc/munge/munge.key
    if [ ! -f /.dockerenv ]; then
        systemctl enable munge || true
        systemctl restart munge || true
    fi
else
    echo "⚠️ $SLURM_BUILD_DIR/munge.key not found. Generating local temporary key if missing..."
    if [ ! -f /etc/munge/munge.key ]; then
        mungekey --force 2>/dev/null || munge -n 2>/dev/null || true
    fi
fi

# 2. Install SLURM client package
echo "📦 Installing SLURM client package..."
SLURM_PKG=$(find "$SLURM_BUILD_DIR" -maxdepth 1 -name "slurm-*.deb" 2>/dev/null | head -n 1 || true)

if [ -n "$SLURM_PKG" ] && [ -f "$SLURM_PKG" ]; then
    echo "   Using custom package from marketplace: $SLURM_PKG"
    dpkg -i --force-overwrite "$SLURM_PKG" || apt-get install -f -y
else
    echo "   Marketplace package not found. Installing official Debian SLURM client packages..."
    apt-get install -y slurm-client
fi

# 3. Configure SLURM
echo "⚙️ Configuring /etc/slurm/slurm.conf..."
mkdir -p /etc/slurm
if [ -f "$SLURM_BUILD_DIR/slurm.conf" ]; then
    ln -sf "$SLURM_BUILD_DIR/slurm.conf" /etc/slurm/slurm.conf
fi

if ! id "slurm" &>/dev/null; then
    useradd -r -s /bin/false slurm || true
fi

# 4. Install sjstat utility
if [ -f "$SLURM_SRC_DIR/contribs/sjstat" ]; then
    echo "📊 Copying sjstat utility from $SLURM_SRC_DIR/contribs/sjstat to /usr/bin/..."
    cp "$SLURM_SRC_DIR/contribs/sjstat" /usr/bin/sjstat
    chmod +x /usr/bin/sjstat
elif [ -f "$SLURM_BUILD_DIR/sjstat" ]; then
    echo "📊 Copying sjstat utility from $SLURM_BUILD_DIR/sjstat to /usr/bin/..."
    cp "$SLURM_BUILD_DIR/sjstat" /usr/bin/sjstat
    chmod +x /usr/bin/sjstat
fi

echo "✅ SLURM client configuration completed successfully!"
