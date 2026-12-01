#!/bin/bash
# ==============================================================================
# LPS / UFRJ - 06_restrict_python.sh
# Debian 13 (Trixie) - Remove virtualenv/pip & Restrict Python to root/cluster
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

if [ -f "$WORK_DIR/config.env" ]; then
    # shellcheck disable=SC1091
    source "$WORK_DIR/config.env"
fi

ADMIN_USER="${ADMIN_USER:-cluster}"
PYADMIN_GROUP="${PYADMIN_GROUP:-pyadmin}"

echo "=============================================================================="
echo "🔒 [Step 6/6] Restricting Python & Removing virtualenv/pip on Bastion"
echo "   Allowed Users : root, $ADMIN_USER (group: $PYADMIN_GROUP)"
echo "=============================================================================="

if [ "$(id -u)" -ne 0 ]; then
    echo "❌ Error: This script must be run as root (or via sudo)." >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive

# 1. Remove Python development & virtual environment packages if installed
echo "🧹 Removing Python virtual environment and pip packages (if present)..."
PY_DEV_PKGS=(
    python-is-python3
    python3-pip
    python3-venv
    python3-virtualenv
    virtualenv
    pipx
    python3-dev
)

TO_PURGE=()
for pkg in "${PY_DEV_PKGS[@]}"; do
    if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        TO_PURGE+=("$pkg")
    fi
done

if [ "${#TO_PURGE[@]}" -gt 0 ]; then
    echo "   Purging: ${TO_PURGE[*]}"
    apt-get purge -y "${TO_PURGE[@]}"
    apt-get autoremove --purge -y
else
    echo "   No Python dev/virtualenv APT packages installed."
fi

# Remove any stray manual/global installs of virtualenv, pip, or conda
rm -f /usr/local/bin/virtualenv /usr/local/bin/pip /usr/local/bin/pip3 /usr/local/bin/conda /usr/local/bin/mamba
rm -f /etc/profile.d/conda.sh
rm -rf /opt/conda /opt/miniconda3 /opt/miniforge3

# 2. Pin APT preferences to prevent accidental installation of virtualenv/pip
echo "📌 Pinning APT preferences to block virtualenv/pip packages..."
mkdir -p /etc/apt/preferences.d
cat << 'EOF' > /etc/apt/preferences.d/99-no-python-dev
Package: python-is-python3 python3-pip python3-venv python3-virtualenv virtualenv pipx
Pin: release *
Pin-Priority: -1
EOF

# 3. Create dedicated group containing only ADMIN_USER (plus root via owner)
echo "👥 Configuring restricted execution group '$PYADMIN_GROUP'..."
if ! getent group "$PYADMIN_GROUP" >/dev/null 2>&1; then
    groupadd --system "$PYADMIN_GROUP"
fi

if id "$ADMIN_USER" >/dev/null 2>&1; then
    usermod -aG "$PYADMIN_GROUP" "$ADMIN_USER"
    echo "   + Added '$ADMIN_USER' to group '$PYADMIN_GROUP'"
else
    echo "   ℹ️ User '$ADMIN_USER' does not exist yet; only root currently has access."
fi

# 4. Restrict execution of Python interpreter binaries via dpkg-statoverride
# Using dpkg-statoverride preserves 0750 root:pyadmin permissions across future apt upgrades
echo "🔐 Restricting Python interpreter binaries to root:$PYADMIN_GROUP (mode 0750)..."
RESTRICTED_COUNT=0
CANDIDATES=()

if [ -e /usr/bin/python3 ]; then
    REAL_PY3="$(readlink -f /usr/bin/python3)"
    [ -f "$REAL_PY3" ] && CANDIDATES+=("$REAL_PY3")
fi

for bin in /usr/bin/python3.[0-9]* /usr/bin/python2.[0-9]*; do
    [ -e "$bin" ] || continue
    [ -L "$bin" ] && continue
    [[ "$bin" == *-config ]] && continue
    if [ -f "$bin" ]; then
        CANDIDATES+=("$bin")
    fi
done

# Deduplicate and apply dpkg-statoverride
if [ "${#CANDIDATES[@]}" -gt 0 ]; then
    mapfile -t UNIQUE_BINS < <(printf "%s\n" "${CANDIDATES[@]}" | sort -u)
    for bin in "${UNIQUE_BINS[@]}"; do
        dpkg-statoverride --remove "$bin" 2>/dev/null || true
        dpkg-statoverride --update --add root "$PYADMIN_GROUP" 0750 "$bin"
        echo "   + Restricted: $bin (root:$PYADMIN_GROUP 0750)"
        RESTRICTED_COUNT=$((RESTRICTED_COUNT + 1))
    done
fi

if [ "$RESTRICTED_COUNT" -eq 0 ]; then
    echo "   ℹ️ No Python binaries found on the system."
fi

echo "✅ Python restriction & virtualenv cleanup completed successfully!"
