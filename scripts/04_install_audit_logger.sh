#!/bin/bash
# ==============================================================================
# LPS / UFRJ - 04_install_audit_logger.sh
# Debian 13 (Trixie) - SSH Session Audit Logger Configuration
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "=============================================================================="
echo "📋 [Step 4/4] Configuring SSH Session Audit Logger (Debian 13)"
echo "=============================================================================="

mkdir -p /etc/pam_scripts
chmod 700 /etc/pam_scripts
chown root:root /etc/pam_scripts

if [ -f "$WORK_DIR/files/login-logger.sh" ]; then
    cp "$WORK_DIR/files/login-logger.sh" /etc/pam_scripts/login-logger.sh
    chmod 755 /etc/pam_scripts/login-logger.sh
fi

# Ensure PAM SSH hook is registered
PAM_SSHD="/etc/pam.d/sshd"
if [ -f "$PAM_SSHD" ]; then
    if ! grep -q "pam_scripts/login-logger.sh" "$PAM_SSHD"; then
        echo "session optional pam_exec.so /etc/pam_scripts/login-logger.sh" >> "$PAM_SSHD"
        echo "   + Added audit logger hook to $PAM_SSHD"
    fi
fi

# Ensure log file exists with restricted permissions
touch /var/log/ssh-auth
chown root:adm /var/log/ssh-auth 2>/dev/null || chown root:root /var/log/ssh-auth
chmod 0640 /var/log/ssh-auth

echo "✅ SSH session audit logger installed successfully!"
