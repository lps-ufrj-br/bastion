#!/bin/bash
# ==============================================================================
# LPS / UFRJ - test_in_docker.sh
# Automated Test Runner for Login Node on Debian 13 (Trixie) via Docker
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DOCKER_IMAGE="${DOCKER_IMAGE:-debian:trixie-slim}"

# Color codes
C_RESET="\033[0m"
C_BOLD="\033[1m"
C_GREEN="\033[32m"
C_RED="\033[31m"
C_YELLOW="\033[33m"
C_CYAN="\033[36m"
C_BLUE="\033[34m"

# ------------------------------------------------------------------------------
# HOST EXECUTION DISPATCHER
# ------------------------------------------------------------------------------
if [ ! -f /.dockerenv ] && [ "${1:-}" != "--inside" ]; then
    TARGET_CMD="${1:-all}"
    shift || true

    echo -e "${C_CYAN}${C_BOLD}==============================================================================${C_RESET}"
    echo -e "${C_CYAN}${C_BOLD}🐳 Launching Login Node Test in Docker ($DOCKER_IMAGE - linux/amd64)${C_RESET}"
    echo -e "${C_CYAN}${C_BOLD}==============================================================================${C_RESET}"

    if [ "$TARGET_CMD" = "shell" ]; then
        exec docker run --rm -it \
            --platform linux/amd64 \
            --privileged \
            -v "$WORK_DIR:/workspace" \
            -w /workspace \
            "$DOCKER_IMAGE" bash -c "
                echo -e '${C_BLUE}ℹ️ Preparing Debian 13 test shell environment (sudo, iproute2, procps, curl)...${C_RESET}'
                export DEBIAN_FRONTEND=noninteractive
                apt-get update -qq && apt-get install -qq -y sudo iproute2 procps ca-certificates curl make >/dev/null
                echo -e '${C_GREEN}🚀 Environment ready! You are in Debian 13 (Trixie amd64).${C_RESET}'
                echo -e '💡 Available commands in this workspace:'
                echo -e '   make network | make base | make slurm | make audit | make 2fa | make all\n'
                exec bash
            "
    fi

    exec docker run --rm \
        --platform linux/amd64 \
        --privileged \
        -v "$WORK_DIR:/workspace" \
        -w /workspace \
        "$DOCKER_IMAGE" bash -c "./tests/test_in_docker.sh --inside $TARGET_CMD $*"
fi

# ------------------------------------------------------------------------------
# CONTAINER EXECUTION LOGIC
# ------------------------------------------------------------------------------
if [ "${1:-}" = "--inside" ]; then
    shift
fi

STEP="${1:-all}"

echo -e "${C_BLUE}ℹ️ Preparing Debian 13 testing environment (apt-get update & basic tools)...${C_RESET}"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -qq -y sudo iproute2 procps ca-certificates curl make >/dev/null

TEST_RESULTS=()

run_step_01() {
    echo -e "\n${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    echo -e "${C_BOLD}🧪 Testing Step 01: Network & Hostname Configuration${C_RESET}"
    echo -e "${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    if ./scripts/01_setup_network.sh 146.164.147.41 login-server; then
        if [ -f /etc/network/interfaces ] && grep -q "146.164.147.41" /etc/network/interfaces; then
            TEST_RESULTS+=("${C_GREEN}[✓] Step 01: Network & Hostname Configuration .......... PASSED${C_RESET}")
            return 0
        fi
    fi
    TEST_RESULTS+=("${C_RED}[✗] Step 01: Network & Hostname Configuration .......... FAILED${C_RESET}")
    return 1
}

run_step_02() {
    echo -e "\n${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    echo -e "${C_BOLD}🧪 Testing Step 02: Base Utilities, NFS & Authentication${C_RESET}"
    echo -e "${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    if ./scripts/02_install_base.sh; then
        if grep -q "vm.panic_on_oom" /etc/sysctl.conf \
            && grep -q "/mnt/market_place" /etc/fstab \
            && [ -f /etc/krb5.conf ] \
            && grep -Eq "^passwd:.*\bldap\b" /etc/nsswitch.conf \
            && grep -Eq "^group:.*\bldap\b" /etc/nsswitch.conf \
            && [ "$(stat -c '%U:%G' /etc/nslcd.conf 2>/dev/null)" = "root:nslcd" ]; then
            TEST_RESULTS+=("${C_GREEN}[✓] Step 02: Base Utilities & Kerberos/LDAP Config ..... PASSED${C_RESET}")
            return 0
        fi
    fi
    TEST_RESULTS+=("${C_RED}[✗] Step 02: Base Utilities & Kerberos/LDAP Config ..... FAILED${C_RESET}")
    return 1
}

run_step_03() {
    echo -e "\n${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    echo -e "${C_BOLD}🧪 Testing Step 03: SLURM Client & Munge${C_RESET}"
    echo -e "${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    if ./scripts/03_install_slurm.sh; then
        if dpkg -s munge &>/dev/null && [ -d /etc/slurm ]; then
            TEST_RESULTS+=("${C_GREEN}[✓] Step 03: SLURM Client & Munge ....................... PASSED${C_RESET}")
            return 0
        fi
    fi
    TEST_RESULTS+=("${C_RED}[✗] Step 03: SLURM Client & Munge ....................... FAILED${C_RESET}")
    return 1
}

run_step_04() {
    echo -e "\n${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    echo -e "${C_BOLD}🧪 Testing Step 04: SSH Session Audit Logger${C_RESET}"
    echo -e "${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    if ./scripts/04_install_audit_logger.sh; then
        if [ -x /etc/pam_scripts/login-logger.sh ] && [ -f /var/log/ssh-auth ]; then
            TEST_RESULTS+=("${C_GREEN}[✓] Step 04: SSH Audit Logger .......................... PASSED${C_RESET}")
            return 0
        fi
    fi
    TEST_RESULTS+=("${C_RED}[✗] Step 04: SSH Audit Logger .......................... FAILED${C_RESET}")
    return 1
}

run_step_05() {
    echo -e "\n${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    echo -e "${C_BOLD}🧪 Testing Step 05: Persistent 2FA (Google Authenticator)${C_RESET}"
    echo -e "${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    if ./scripts/05_install_2fa.sh; then
        if dpkg -s libpam-google-authenticator &>/dev/null \
            && [ -x /usr/local/bin/set2fa ] \
            && grep -q "pam_google_authenticator.so.*nullok" /etc/pam.d/sshd \
            && ! grep -q "pam_succeed_if.so" /etc/pam.d/sshd; then
            TEST_RESULTS+=("${C_GREEN}[✓] Step 05: Persistent 2FA Setup (Opt-in) ............. PASSED${C_RESET}")
            return 0
        fi
    fi
    TEST_RESULTS+=("${C_RED}[✗] Step 05: Persistent 2FA Setup ...................... FAILED${C_RESET}")
    return 1
}

run_step_06() {
    echo -e "\n${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    echo -e "${C_BOLD}🧪 Testing Step 06: Python Restriction & virtualenv Removal${C_RESET}"
    echo -e "${C_BOLD}------------------------------------------------------------------------------${C_RESET}"
    id cluster &>/dev/null || useradd -m -s /bin/bash cluster
    id testuser &>/dev/null || useradd -m -s /bin/bash testuser
    if ./scripts/06_restrict_python.sh; then
        local ok=true
        if command -v virtualenv &>/dev/null || command -v pip &>/dev/null || command -v pip3 &>/dev/null; then
            ok=false
        fi
        if [ ! -f /etc/apt/preferences.d/99-no-python-dev ]; then
            ok=false
        fi
        if command -v python3 &>/dev/null; then
            python3 --version &>/dev/null || ok=false
            su -s /bin/bash cluster -c "python3 --version" &>/dev/null || ok=false
            if su -s /bin/bash testuser -c "python3 --version" &>/dev/null; then
                ok=false
            fi
        fi
        if [ "$ok" = true ]; then
            TEST_RESULTS+=("${C_GREEN}[✓] Step 06: Python Restriction & No virtualenv ........ PASSED${C_RESET}")
            return 0
        fi
    fi
    TEST_RESULTS+=("${C_RED}[✗] Step 06: Python Restriction & No virtualenv ........ FAILED${C_RESET}")
    return 1
}

case "$STEP" in
    01|network)
        run_step_01 || true
        ;;
    02|base)
        run_step_01 || true
        run_step_02 || true
        ;;
    03|slurm)
        run_step_03 || true
        ;;
    04|audit)
        run_step_04 || true
        ;;
    05|2fa)
        run_step_05 || true
        ;;
    06|restrict-python)
        run_step_06 || true
        ;;
    all)
        run_step_01 || true
        run_step_02 || true
        run_step_03 || true
        run_step_04 || true
        run_step_05 || true
        run_step_06 || true
        ;;
    *)
        echo -e "${C_RED}❌ Unknown test target: $STEP${C_RESET}"
        echo -e "Available targets: 01, 02, 03, 04, 05, 06, all, shell"
        exit 1
        ;;
esac

echo -e "\n${C_BOLD}==============================================================================${C_RESET}"
echo -e "${C_BOLD}📊 DEBIAN 13 TEST EXECUTION SUMMARY${C_RESET}"
echo -e "${C_BOLD}==============================================================================${C_RESET}"
FAIL_COUNT=0
for res in "${TEST_RESULTS[@]}"; do
    echo -e "$res"
    if [[ "$res" == *"FAILED"* ]]; then
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
done

if [ $FAIL_COUNT -eq 0 ]; then
    echo -e "\n${C_GREEN}${C_BOLD}🎉 ALL DEBIAN 13 TESTS PASSED SUCCESSFULLY!${C_RESET}\n"
    exit 0
else
    echo -e "\n${C_RED}${C_BOLD}❌ SOME TESTS FAILED ($FAIL_COUNT failure(s)).${C_RESET}\n"
    exit 1
fi
