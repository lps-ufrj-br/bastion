# Login Node - Bastion Server (Debian 13 Trixie + 2FA)

[![Debian 13](https://img.shields.io/badge/Debian-13%20Trixie-A81D33?style=flat&logo=debian&logoColor=white)](https://www.debian.org/)
[![2FA](https://img.shields.io/badge/2FA-Google%20Authenticator-4285F4?style=flat&logo=google)](https://github.com/google/google-authenticator-libpam)
[![Slurm](https://img.shields.io/badge/Slurm-Client-00599C?style=flat)](https://slurm.schedmd.com/)
[![Kerberos](https://img.shields.io/badge/Auth-Kerberos%20%26%20LDAP-critical?style=flat)](https://web.mit.edu/kerberos/)

This repository contains modular scripts and an orchestrating **Makefile** for installing and configuring the **Login Server (`login.lps.ufrj.br`)** on **Debian 13 (Trixie)**.

The Login Node is the primary SSH bastion gateway for the Caloba HPC cluster at LPS/UFRJ. It allows users to authenticate via Kerberos/LDAP, access their shared `/home` and datasets over NFS, and submit compute jobs to the SLURM workload manager.

---

## 📁 Repository Structure

```text
login-node/
├── Makefile                        # Main orchestration targets with interactive prompts
├── README.md                       # Documentation & instructions
├── PROPOSTA.md                     # Technical proposal & task breakdown
├── config.env                      # Local node environment variables
├── .gitignore                      # Git ignored patterns
├── scripts/
│   ├── 01_setup_network.sh         # Static networking, hostname & passwordless sudo
│   ├── 02_install_base.sh          # Sysctl, NFS shares, silent Kerberos/LDAP & SSHD
│   ├── 03_install_slurm.sh         # SLURM client tools, munge key & sjstat
│   ├── 04_install_audit_logger.sh  # PAM SSH session logger (/var/log/ssh-auth)
│   └── 05_install_2fa.sh           # Persistent 2FA Google Authenticator setup on NFS
├── files/
│   ├── 00-main-message             # Login MOTD banner
│   ├── 60-lps-sshd.conf            # SSH server drop-in (/etc/ssh/sshd_config.d/) with 2FA
│   ├── timesyncd.conf              # NTP configuration
│   ├── krb5.conf                   # Kerberos client template
│   ├── nslcd.conf                  # LDAP client template
│   ├── login-logger.sh             # PAM session audit logger script
│   └── set2fa                      # CLI assistant with English tutorial and ASCII QR code
└── tests/
    └── test_in_docker.sh           # Automated Docker validation in Debian 13 (Trixie)
```

---

## 🛠️ Makefile Commands

You can run the full automated setup or execute individual phases:

```bash
# Display help and all available targets
make help

# Run complete interactive installation (steps 1 through 5)
sudo make install

# Or execute specific steps individually:
sudo make network      # [Step 1] Configure static networking and hostname (interactive)
sudo make base         # [Step 2] Install base utilities, NFS, Kerberos & LDAP
sudo make slurm        # [Step 3] Install SLURM client & munge authentication
sudo make audit        # [Step 4] Configure SSH session audit logger
sudo make 2fa          # [Step 5] Configure persistent 2FA Google Authenticator

# 🔐 Two-Factor Authentication Utility:
set2fa                 # Launch interactive 2FA setup assistant for current user

# Utilities:
sudo make motd         # Re-apply MOTD welcome message
sudo make reboot       # Reboot machine to apply kernel/service changes

# 🧪 Docker Validation (Debian 13 amd64 container simulation)
make test-all          # Run validation matrix across all steps in Debian 13
make test-step STEP=05 # Validate specific step (e.g. step 5 2FA setup)
make test-shell        # Open interactive shell inside Debian 13 container
```

---

## ⚙️ Configuration (`config.env`)

The [`config.env`](config.env) file sets default parameters:

```bash
NODE_HOSTNAME="login-server"
NODE_IP="146.164.147.41"
NETMASK="24"
GATEWAY="146.164.147.1"
DOMAIN="lps.ufrj.br"
ADMIN_USER="cluster"
NFS_2FA_DIR="/mnt/market_place/security/2fa"
```

> **Tip:** When executing `sudo make install` or `sudo make network`, you will be prompted for hostname, IP, gateway, etc., with these defaults pre-filled (press <kbd>Enter</kbd> to accept).

---

## 🔐 Two-Factor Authentication (2FA) Architecture

- **Persistent Storage:** All 2FA secrets are saved in `/mnt/market_place/security/2fa/${USER}.google_authenticator` on the central NFS storage. Reformatting or reinstalling the `login-server` does not invalidate users' authenticators!
- **Enforcement Rules in PAM (`/etc/pam.d/sshd`):**
  - **Account `cluster`:** 2FA is **strict and mandatory**. Access via SSH is refused without the 6-digit TOTP code.
  - **Domain Users (LDAP):** 2FA is **optional (`nullok`)**. Users who run `set2fa` will have 2FA required on subsequent logins; users who have not yet configured it can continue logging in with their password.
- **Interactive Setup Assistant (`set2fa`):**
  - Displays instructions in English on how to install Google Authenticator, Authy, or Microsoft Authenticator (Android/iOS).
  - Renders an ASCII QR Code directly inside the terminal.
  - Generates 5 emergency recovery scratch codes.
  - Verifies the user's initial code before persisting the configuration.

---

## 📋 Script Catalog

| Script / Target | Description |
| :--- | :--- |
| `make install` | Master orchestrator. Runs steps 1 to 5 with interactive parameter prompts. |
| `make network` / [`scripts/01_setup_network.sh`](scripts/01_setup_network.sh) | Detects active interface, configures `/etc/network/interfaces`, sets hostname, and enables passwordless sudo. |
| `make base` / [`scripts/02_install_base.sh`](scripts/02_install_base.sh) | Sets kernel panic rules, mounts resilient NFS shares (`/home`, `/mnt/market_place`, `/mnt/shared/...`), preseeds debconf silently, and configures Kerberos/LDAP + PAM `mkhomedir`. |
| `make slurm` / [`scripts/03_install_slurm.sh`](scripts/03_install_slurm.sh) | Installs `munge` (syncs `munge.key`), installs SLURM client tools, links `/etc/slurm/slurm.conf`, and adds `sjstat`. |
| `make audit` / [`scripts/04_install_audit_logger.sh`](scripts/04_install_audit_logger.sh) | Deploys session logger in PAM (`/etc/pam_scripts/login-logger.sh`) recording logins to `/var/log/ssh-auth`. |
| `make 2fa` / [`scripts/05_install_2fa.sh`](scripts/05_install_2fa.sh) | Installs `libpam-google-authenticator`, prepares `/mnt/market_place/security/2fa`, updates PAM/SSHD, and installs `/usr/local/bin/set2fa`. |
| `set2fa` / [`files/set2fa`](files/set2fa) | User-facing interactive 2FA setup assistant with English tutorial and ASCII QR code generator. |
| `make motd` | Utility to reload the MOTD banner in `/etc/update-motd.d/00-main-message`. |
