#!/bin/bash
# ==============================================================================
# LPS / UFRJ - 05_install_2fa.sh
# Debian 13 (Trixie) - Google Authenticator 2FA Setup with NFS Persistence
# Opt-in mode for all users: installs packages and configures PAM with nullok;
# individual 2FA secrets are ONLY generated when a user runs `set2fa`.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

if [ -f "$WORK_DIR/config.env" ]; then
    # shellcheck disable=SC1091
    source "$WORK_DIR/config.env"
fi

NFS_2FA_DIR="${NFS_2FA_DIR:-/mnt/market_place/security/2fa}"

echo "=============================================================================="
echo "🔐 [Step 5/7] Configuring Two-Factor Authentication (2FA) (Debian 13)"
echo "   Storage Directory : $NFS_2FA_DIR"
echo "   Policy            : Opt-in for all users (nullok; activated via 'set2fa')"
echo "=============================================================================="

export DEBIAN_FRONTEND=noninteractive

# 1. Install PAM Google Authenticator and QR utilities
echo "📦 Installing libpam-google-authenticator, qrencode, and oathtool..."
apt-get update -y
apt-get install -y libpam-google-authenticator qrencode oathtool

# 2. Ensure persistent storage directory exists (sticky bit: each user owns only their secret)
echo "💾 Preparing persistent 2FA storage directory ($NFS_2FA_DIR)..."
mkdir -p "$NFS_2FA_DIR"
chmod 1777 "$NFS_2FA_DIR"

# 3. Deploy CLI tools (including set2fa) via 07_setup_tools.sh
if [ -x "$SCRIPT_DIR/07_setup_tools.sh" ]; then
    ENABLE_2FA=true "$SCRIPT_DIR/07_setup_tools.sh"
fi

# 4. Configure SSH drop-in to allow Keyboard-Interactive auth
echo "🔒 Configuring OpenSSH Server for 2FA..."
mkdir -p /etc/ssh/sshd_config.d
if [ -f "$WORK_DIR/files/60-lps-sshd.conf" ]; then
    cp "$WORK_DIR/files/60-lps-sshd.conf" /etc/ssh/sshd_config.d/60-lps-sshd.conf
fi

# 5. Configure PAM for SSH (/etc/pam.d/sshd) — Opt-in (nullok) for all users
PAM_SSHD="/etc/pam.d/sshd"
echo "⚙️ Configuring opt-in PAM 2FA rule (nullok) in $PAM_SSHD..."

if [ -f "$PAM_SSHD" ]; then
    # Clean any previous LPS 2FA configuration block (including legacy strict admin rules)
    sed -i '/# LPS 2FA CONFIGURATION/d' "$PAM_SSHD"
    sed -i '/# Rule 1: Admin user/d' "$PAM_SSHD"
    sed -i '/# Rule 2: Other domain users/d' "$PAM_SSHD"
    sed -i '/pam_succeed_if\.so user [=!]=/d' "$PAM_SSHD"
    sed -i '/pam_google_authenticator\.so/d' "$PAM_SSHD"

    # Append opt-in 2FA rule:
    # - Users WITHOUT a secret file in $NFS_2FA_DIR log in normally (nullok)
    # - Users who run `set2fa` immediately get TOTP 2FA enforced on every SSH login
    cat <<EOF >> "$PAM_SSHD"

# LPS 2FA CONFIGURATION (Persistent on NFS - Opt-in via set2fa)
auth required pam_google_authenticator.so secret=$NFS_2FA_DIR/\${USER}.google_authenticator nullok
EOF
fi

# 6. Restart SSH daemon if not running inside blank container
if [ ! -f /.dockerenv ]; then
    systemctl restart ssh || systemctl restart sshd || true
fi

echo "✅ Two-Factor Authentication (2FA) packages and opt-in PAM configured!"
echo "   ℹ️  No 2FA keys were generated automatically. Users can opt in anytime by running: set2fa"
