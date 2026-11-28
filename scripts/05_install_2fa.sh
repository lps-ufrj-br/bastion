#!/bin/bash
# ==============================================================================
# LPS / UFRJ - 05_install_2fa.sh
# Debian 13 (Trixie) - Google Authenticator 2FA Setup with NFS Persistence
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

if [ -f "$WORK_DIR/config.env" ]; then
    # shellcheck disable=SC1091
    source "$WORK_DIR/config.env"
fi

NFS_2FA_DIR="${NFS_2FA_DIR:-/mnt/market_place/security/2fa}"
ADMIN_USER="${ADMIN_USER:-cluster}"

echo "=============================================================================="
echo "🔐 [Step 5/5] Configuring Two-Factor Authentication (2FA) (Debian 13)"
echo "   Storage Directory : $NFS_2FA_DIR"
echo "   Enforced User     : $ADMIN_USER (Strict 2FA)"
echo "   Domain Users      : Optional / Opt-in (nullok)"
echo "=============================================================================="

export DEBIAN_FRONTEND=noninteractive

# 1. Install PAM Google Authenticator and QR utilities
echo "📦 Installing libpam-google-authenticator and qrencode..."
apt-get update -y
apt-get install -y libpam-google-authenticator qrencode oathtool

# 2. Ensure persistent storage directory exists
echo "💾 Preparing persistent 2FA storage directory ($NFS_2FA_DIR)..."
mkdir -p "$NFS_2FA_DIR"
chmod 1777 "$NFS_2FA_DIR"

# 3. Deploy the set2fa command to /usr/local/bin
echo "🚀 Installing global CLI assistant /usr/local/bin/set2fa..."
if [ -f "$WORK_DIR/files/set2fa" ]; then
    cp "$WORK_DIR/files/set2fa" /usr/local/bin/set2fa
    chmod 0755 /usr/local/bin/set2fa
    ln -sf /usr/local/bin/set2fa /usr/local/bin/setup-2fa
fi

# 4. Configure SSH drop-in to allow Keyboard-Interactive auth
echo "🔒 Configuring OpenSSH Server for 2FA..."
mkdir -p /etc/ssh/sshd_config.d
if [ -f "$WORK_DIR/files/60-lps-sshd.conf" ]; then
    cp "$WORK_DIR/files/60-lps-sshd.conf" /etc/ssh/sshd_config.d/60-lps-sshd.conf
fi

# 5. Configure PAM for SSH (/etc/pam.d/sshd)
PAM_SSHD="/etc/pam.d/sshd"
echo "⚙️ Configuring PAM conditional authentication rules in $PAM_SSHD..."

if [ -f "$PAM_SSHD" ]; then
    # Remove existing 2FA lines if previously injected
    sed -i '/pam_google_authenticator.so/d' "$PAM_SSHD"
    sed -i '/# LPS 2FA CONFIGURATION/d' "$PAM_SSHD"

    # Append conditional 2FA rules:
    # 1. If user is cluster -> MUST have valid 2FA token (no nullok)
    # 2. If user is not cluster -> 2FA is optional (nullok: allowed if no secret exists)
    cat <<EOF >> "$PAM_SSHD"

# LPS 2FA CONFIGURATION (Persistent on NFS)
# Rule 1: Admin user ($ADMIN_USER) requires strict 2FA
auth [default=1 success=ignore] pam_succeed_if.so user = $ADMIN_USER
auth required pam_google_authenticator.so secret=$NFS_2FA_DIR/\${USER}.google_authenticator

# Rule 2: Other domain users have opt-in 2FA (nullok allows users without secret to log in)
auth [default=1 success=ignore] pam_succeed_if.so user != $ADMIN_USER
auth required pam_google_authenticator.so secret=$NFS_2FA_DIR/\${USER}.google_authenticator nullok
EOF
fi

# 6. Restart SSH daemon if not running inside blank container
if [ ! -f /.dockerenv ]; then
    systemctl restart ssh || systemctl restart sshd || true
fi

echo "✅ Two-Factor Authentication (2FA) configured successfully!"
