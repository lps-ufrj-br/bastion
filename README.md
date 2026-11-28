# Login Node - Bastion Server (Debian 13 Trixie + 2FA)

[![Debian 13](https://img.shields.io/badge/Debian-13%20Trixie-A81D33?style=flat&logo=debian&logoColor=white)](https://www.debian.org/)
[![2FA](https://img.shields.io/badge/2FA-Google%20Authenticator-4285F4?style=flat&logo=google)](https://github.com/google/google-authenticator-libpam)
[![Slurm](https://img.shields.io/badge/Slurm-Client-00599C?style=flat)](https://slurm.schedmd.com/)
[![Kerberos](https://img.shields.io/badge/Auth-Kerberos%20%26%20LDAP-critical?style=flat)](https://web.mit.edu/kerberos/)

This repository contains modular scripts and an orchestrating **Makefile** for installing and configuring the **Login Server (`login.lps.ufrj.br`)** on **Debian 13 (Trixie)**.

The Login Node is the primary SSH bastion gateway for the Caloba HPC cluster at LPS/UFRJ. It allows users to authenticate via Kerberos/LDAP, access their shared `/home` and datasets over NFS, and submit compute jobs to the SLURM workload manager.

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
SLURM_BUILD_DIR="/mnt/market_place/slurm_build"
SLURM_VERSION="24.11.1"
SLURM_SRC_DIR="/mnt/market_place/slurm_build/slurm-24.11.1"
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

---

## 📖 Manual Step-by-Step Installation Guide

For administrators who wish to understand each component in depth or perform the installation manually without the Makefile orchestrator, this section explains each step, the tools involved, their purpose, and their exact configuration.

---

### Step 1: Network, Hostname & Administrative Privileges

**Objective:** Establish a deterministic static network identity for the Bastion host and ensure passwordless administrative escalation for the local cluster manager.

1. **Physical Interface Auto-Detection:**  
   Identifies the active Ethernet network adapter (ignoring virtual or loopback interfaces):
   ```bash
   IFACE=$(ip -o link show | awk -F': ' '$2 !~ "^(lo|docker|veth|br-|vir|wl)" {print $2; exit}')
   ```

2. **Hostname & `/etc/hosts`:**  
   Sets the server hostname to `login-server` (or custom value) and ensures local DNS resolution:
   ```bash
   hostnamectl set-hostname login-server
   echo -e "146.164.147.41\tlogin-server.lps.ufrj.br\tlogin-server" >> /etc/hosts
   ```

3. **Debian Static Network Interface (`/etc/network/interfaces`):**  
   Configures the network statically for the DMZ / external subnet:
   ```text
   auto <IFACE>
   iface <IFACE> inet static
       address 146.164.147.41/24
       gateway 146.164.147.1
       dns-nameservers 146.164.147.2 8.8.8.8 8.8.4.4
       dns-search lps.ufrj.br
   ```

4. **Sudoers NOPASSWD for `cluster`:**  
   Allows automation and administration without manual password prompts:
   ```bash
   echo "cluster ALL=(ALL:ALL) NOPASSWD: ALL" > /etc/sudoers.d/cluster
   chmod 0440 /etc/sudoers.d/cluster
   ```

---

### Step 2: System Hardening, NFS Shares & Centralized Authentication

**Objective:** Protect against kernel lockups, mount central laboratory storage safely, and enable seamless domain logins via Kerberos (KDC) and LDAP (NSS).

1. **Kernel OOM Constraints (`/etc/sysctl.conf`):**  
   If the bastion host runs out of memory, force an orderly kernel reboot after 10 seconds instead of hanging the entire system:
   ```bash
   vm.panic_on_oom=1
   kernel.panic=10
   ```

2. **Resilient NFS Storage Mounts (`/etc/fstab`):**  
   Mounts the user home directories and shared tools with boot-protection flags:
   - `_netdev`: Waits until the network stack is up before attempting to mount.
   - `nofail`: Prevents boot aborts if a storage node is temporarily offline.
   - `rsize=32768,wsize=32768,bg,intr`: High throughput and interruptible I/O.
   ```text
   10.1.1.202:/volume1/homes /home nfs _netdev,nofail,rsize=32768,wsize=32768,bg,intr,sync 0 0
   10.1.1.202:/volume1/market_place /mnt/market_place nfs _netdev,nofail,rsize=32768,wsize=32768,bg,intr,sync 0 0
   10.1.1.204:/shares/projects /mnt/shared/storage03/projects nfs _netdev,nofail,rsize=32768,wsize=32768,bg,intr,sync 0 0
   ```

3. **Silent Debconf Preseeding:**  
   Avoids interactive dialog prompts during automated package installations:
   ```bash
   cat <<EOF | debconf-set-selections
   krb5-config krb5-config/default_realm string LPS.UFRJ.BR
   krb5-config krb5-config/kerberos_servers string auth-server.lps.ufrj.br
   krb5-config krb5-config/admin_server string auth-server.lps.ufrj.br
   nslcd nslcd/ldap-uris string ldap://auth-server.lps.ufrj.br
   nslcd nslcd/ldap-base string dc=lps,dc=ufrj,dc=br
   libpam-runtime libpam-runtime/profiles multiselect unix, krb5, ldap, mkhomedir
   EOF
   ```

4. **Kerberos & LDAP NSS Packages:**  
   Installs `krb5-user`, `libpam-krb5`, `libnss-ldapd` and `nslcd`. Deploys templates to `/etc/krb5.conf` and `/etc/nslcd.conf`.

5. **Automatic Home Creation via PAM:**  
   Ensures that new users logging in for the first time automatically have their skeleton home directory initialized:
   ```text
   # In /etc/pam.d/common-session
   session required pam_mkhomedir.so skel=/etc/skel/ umask=022
   ```

---

### Step 3: SLURM Workload Manager Client & Munge

**Objective:** Allow users connected to the Login Server to monitor partitions (`sinfo`), inspect cluster status (`sjstat`), and submit batch jobs (`sbatch`) without running compute workloads directly on this bastion.

1. **Munge Authentication Daemon:**  
   Munge provides cryptographic Uid/Gid authentication across cluster nodes.
   - Install packages: `apt-get install -y munge libmunge-dev libmunge2`
   - Synchronize cluster shared key:
     ```bash
     cp /mnt/market_place/slurm_build/munge.key /etc/munge/munge.key
     chown munge:munge /etc/munge/munge.key
     chmod 400 /etc/munge/munge.key
     systemctl enable --now munge
     ```

2. **SLURM Client Tools:**  
   Installs the compiled `.deb` package from the shared marketplace (`$SLURM_BUILD_DIR/slurm-*.deb`) or official Debian `slurm-client`.
   - Links the global configuration:
     ```bash
     mkdir -p /etc/slurm
     ln -sf /mnt/market_place/slurm_build/slurm.conf /etc/slurm/slurm.conf
     ```

3. **`sjstat` Cluster Monitor Utility:**  
   Installs the custom job/partition overview tool into `/usr/bin/sjstat` from `$SLURM_SRC_DIR/contribs/sjstat` (or `$SLURM_BUILD_DIR/sjstat`).

---

### Step 4: SSH Session Audit Logger

**Objective:** Maintain an unforgeable local audit log of all SSH connections, recording timestamp, connection status, username, and source IP address.

1. **Deploy Logger Script:**  
   Installs `files/login-logger.sh` into `/etc/pam_scripts/login-logger.sh` (permissions `0755`, owned by `root`).
2. **PAM Execution Hook:**  
   Injects into `/etc/pam.d/sshd`:
   ```text
   session optional pam_exec.so /etc/pam_scripts/login-logger.sh
   ```
3. **Audit Log File:**  
   Creates `/var/log/ssh-auth` (permissions `0640`, group `adm`) which appends logs formatted as:
   ```text
   [2026-11-27T23:00:00-03:00] open_session: jodafons from 187.x.x.x
   [2026-11-27T23:45:00-03:00] close_session: jodafons from 187.x.x.x
   ```

---

### Step 5: Persistent Two-Factor Authentication (2FA - TOTP)

**Objective:** Protect the bastion gateway against unauthorized access while ensuring 2FA secrets persist across server reinstallations or hardware failures.

1. **Package Requirements:**  
   Installs `libpam-google-authenticator`, `qrencode` (ASCII rendering), and `oathtool`.
2. **Persistent Directory on Central Storage:**  
   Creates a dedicated folder on the NFS storage with sticky bit permissions:
   ```bash
   mkdir -p /mnt/market_place/security/2fa
   chmod 1777 /mnt/market_place/security/2fa
   ```
3. **OpenSSH Server Configuration (`/etc/ssh/sshd_config.d/60-lps-sshd.conf`):**  
   Enables PAM and keyboard-interactive authentication:
   ```text
   UsePAM yes
   KbdInteractiveAuthentication yes
   PasswordAuthentication yes
   ```
4. **PAM Conditional Rules (`/etc/pam.d/sshd`):**  
   Enforces strict 2FA for the administrative user (`cluster`) while allowing domain users an opt-in grace period:
   ```text
   # Rule 1: Administrative user requires strict 2FA
   auth [default=1 success=ignore] pam_succeed_if.so user = cluster
   auth required pam_google_authenticator.so secret=/mnt/market_place/security/2fa/${USER}.google_authenticator

   # Rule 2: Domain users have optional 2FA (nullok allows logins if secret does not exist)
   auth [default=1 success=ignore] pam_succeed_if.so user != cluster
   auth required pam_google_authenticator.so secret=/mnt/market_place/security/2fa/${USER}.google_authenticator nullok
   ```
5. **Interactive User Setup CLI (`set2fa`):**  
   Users run `set2fa` in their terminal to be guided through installing an app, scanning their ASCII QR code, and verifying their first TOTP token.
