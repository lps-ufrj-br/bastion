# ==============================================================================
# LPS / UFRJ - Makefile for Login Node Installation and Maintenance (Debian 13)
# ==============================================================================
.DEFAULT_GOAL := help

SHELL := /bin/bash
SCRIPTS_DIR := scripts
TESTS_DIR := tests
CONFIG_ENV := config.env

# ANSI Color Codes
C_RESET  := \033[0m
C_BOLD   := \033[1m
C_RED    := \033[31m
C_GREEN  := \033[32m
C_YELLOW := \033[33m
C_BLUE   := \033[34m
C_PURPLE := \033[35m
C_CYAN   := \033[36m
C_WHITE  := \033[37m

# Variables from config.env (with fallbacks)
DEFAULT_HOSTNAME ?= $(shell awk -F'=' '/^NODE_HOSTNAME=/ {gsub(/["$${}]/, ""); split($$2, a, ":-"); print (length(a)>1 ? a[2] : a[1])}' $(CONFIG_ENV) 2>/dev/null || echo "login-server")
DEFAULT_IP       ?= $(shell awk -F'=' '/^NODE_IP=/ {gsub(/["$${}]/, ""); split($$2, a, ":-"); print (length(a)>1 ? a[2] : a[1])}' $(CONFIG_ENV) 2>/dev/null || echo "146.164.147.41")
DEFAULT_GATEWAY  ?= $(shell awk -F'=' '/^GATEWAY=/ {gsub(/["$${}]/, ""); split($$2, a, ":-"); print (length(a)>1 ? a[2] : a[1])}' $(CONFIG_ENV) 2>/dev/null || echo "146.164.147.1")
DEFAULT_NETMASK  ?= $(shell awk -F'=' '/^NETMASK=/ {gsub(/["$${}]/, ""); split($$2, a, ":-"); print (length(a)>1 ? a[2] : a[1])}' $(CONFIG_ENV) 2>/dev/null || echo "24")
DEFAULT_DNS      ?= $(shell awk -F'=' '/^DNS_SERVERS=/ {gsub(/["$${}]/, ""); split($$2, a, ":-"); print (length(a)>1 ? a[2] : a[1])}' $(CONFIG_ENV) 2>/dev/null || echo "146.164.147.2")
DEFAULT_ADMIN    ?= $(shell awk -F'=' '/^ADMIN_USER=/ {gsub(/["$${}]/, ""); split($$2, a, ":-"); print (length(a)>1 ? a[2] : a[1])}' $(CONFIG_ENV) 2>/dev/null || echo "cluster")

NODE_HOSTNAME ?= $(DEFAULT_HOSTNAME)
NODE_IP       ?= $(DEFAULT_IP)
GATEWAY       ?= $(DEFAULT_GATEWAY)
NETMASK       ?= $(DEFAULT_NETMASK)
ENABLE_2FA    ?= true

.PHONY: help
help: ## Display this help menu with instructions and available targets
	@echo "=============================================================================="
	@echo "🛠️  LPS Login Node - Debian 13 Installation & Maintenance"
	@echo "=============================================================================="
	@echo "🚀 Main Operations:"
	@printf "  $(C_CYAN)%-20s$(C_RESET) %s\n" "install" "Interactive automated installation (steps 1 through 7, with 2FA)"
	@printf "  $(C_CYAN)%-20s$(C_RESET) %s\n" "install-no-2fa" "Interactive automated installation WITHOUT 2FA (steps 1-4 + 6-7)"
	@printf "  $(C_CYAN)%-20s$(C_RESET) %s\n" "setup-tools" "Install/update all CLI tools from files/tools/ to /usr/local/bin"
	@printf "  $(C_CYAN)%-20s$(C_RESET) %s\n" "reboot" "Reboot machine to apply kernel and system service updates"
	@echo ""
	@echo "📋 Step-by-Step Installation:"
	@printf "  $(C_GREEN)%-20s$(C_RESET) %s\n" "[Step 1] network" "Configure static network, hostname, and NOPASSWD sudo"
	@printf "  $(C_GREEN)%-20s$(C_RESET) %s\n" "[Step 2] base" "Install base packages, NFS mounts, Kerberos & LDAP"
	@printf "  $(C_GREEN)%-20s$(C_RESET) %s\n" "[Step 3] slurm" "Install SLURM client tools, munge & sjstat"
	@printf "  $(C_GREEN)%-20s$(C_RESET) %s\n" "[Step 4] audit" "Install SSH session audit logger (/var/log/ssh-auth)"
	@printf "  $(C_GREEN)%-20s$(C_RESET) %s\n" "[Step 5] 2fa" "Install persistent Google Authenticator 2FA on market_place"
	@printf "  $(C_GREEN)%-20s$(C_RESET) %s\n" "[Step 6] restrict-python" "Remove virtualenv/pip & restrict Python to root/cluster"
	@printf "  $(C_GREEN)%-20s$(C_RESET) %s\n" "[Step 7] setup-tools" "Deploy/update CLI tools from files/tools/ (e.g. set2fa)"
	@echo ""
	@echo "🔧 Utilities:"
	@printf "  $(C_BLUE)%-20s$(C_RESET) %s\n" "resolv" "Write persistent static /etc/resolv.conf without touching IP/hostname"
	@printf "  $(C_BLUE)%-20s$(C_RESET) %s\n" "motd" "Re-apply custom MOTD welcome screen (/etc/update-motd.d/)"
	@printf "  $(C_BLUE)%-20s$(C_RESET) %s\n" "set2fa" "Launch interactive 2FA setup assistant for current user"
	@echo ""
	@echo "🧪 Docker Validation (Debian 13 amd64):"
	@printf "  $(C_PURPLE)%-20s$(C_RESET) %s\n" "test-all" "Run automated validation matrix across all steps (01-06)"
	@printf "  $(C_PURPLE)%-20s$(C_RESET) %s\n" "test-step" "Validate a single step in Debian 13 (e.g. make test-step STEP=06)"
	@printf "  $(C_PURPLE)%-20s$(C_RESET) %s\n" "test-shell" "Launch interactive test shell in clean Debian 13 container"
	@echo "=============================================================================="

.PHONY: check-root
check-root:
	@if [ "$$(id -u)" -ne 0 ]; then \
		echo -e "$(C_RED)❌ Error: This target must be executed as root (or via sudo).$(C_RESET)"; \
		exit 1; \
	fi

.PHONY: install install-no-2fa
install: check-root ## Run the complete setup sequentially (Steps 1 to 6; set ENABLE_2FA=false to skip 2FA)
	@echo "=============================================================================="
	@echo "🚀 Starting Full Login Node Setup (Debian 13) [2FA: $(ENABLE_2FA)]"
	@echo "=============================================================================="
	@read -p "[?] Enter Node Hostname [$(DEFAULT_HOSTNAME)]: " in_host; \
	HOST_TO_USE=$${in_host:-$(DEFAULT_HOSTNAME)}; \
	read -p "[?] Enter Node IP Address [$(DEFAULT_IP)]: " in_ip; \
	IP_TO_USE=$${in_ip:-$(DEFAULT_IP)}; \
	read -p "[?] Enter Gateway IP [$(DEFAULT_GATEWAY)]: " in_gw; \
	GW_TO_USE=$${in_gw:-$(DEFAULT_GATEWAY)}; \
	read -p "[?] Enter Subnet Netmask CIDR [$(DEFAULT_NETMASK)]: " in_mask; \
	MASK_TO_USE=$${in_mask:-$(DEFAULT_NETMASK)}; \
	echo ""; \
	echo "------------------------------------------------------------------------------"; \
	echo "📋 Configuration Summary:"; \
	echo "   Hostname     : $$HOST_TO_USE"; \
	echo "   IP / Netmask : $$IP_TO_USE/$$MASK_TO_USE"; \
	echo "   Gateway      : $$GW_TO_USE"; \
	echo "   2FA Enabled  : $(ENABLE_2FA)"; \
	echo "------------------------------------------------------------------------------"; \
	echo ""; \
	NODE_IP="$$IP_TO_USE" NODE_HOSTNAME="$$HOST_TO_USE" GATEWAY="$$GW_TO_USE" NETMASK="$$MASK_TO_USE" \
		./$(SCRIPTS_DIR)/01_setup_network.sh "$$IP_TO_USE" "$$HOST_TO_USE"
	@./$(SCRIPTS_DIR)/02_install_base.sh
	@./$(SCRIPTS_DIR)/03_install_slurm.sh
	@./$(SCRIPTS_DIR)/04_install_audit_logger.sh
	@if [ "$(ENABLE_2FA)" = "true" ]; then \
		./$(SCRIPTS_DIR)/05_install_2fa.sh; \
	else \
		echo "⏭️  Skipping Step 5 (2FA disabled via ENABLE_2FA=$(ENABLE_2FA))."; \
	fi
	@./$(SCRIPTS_DIR)/06_restrict_python.sh
	@ENABLE_2FA="$(ENABLE_2FA)" ./$(SCRIPTS_DIR)/07_setup_tools.sh
	@echo ""
	@if [ "$(ENABLE_2FA)" = "true" ] && [ ! -f /mnt/market_place/security/2fa/$(DEFAULT_ADMIN).google_authenticator ]; then \
		echo "=============================================================================="; \
		echo "⚠️  Action Required: Setting up 2FA for administrative user '$(DEFAULT_ADMIN)'"; \
		echo "=============================================================================="; \
		/usr/local/bin/set2fa || true; \
	fi
	@echo ""
	@echo "=============================================================================="
	@echo "🎉 Installation complete! Please reboot the machine (sudo make reboot)."
	@echo "=============================================================================="

install-no-2fa: check-root ## Run complete setup WITHOUT 2FA (steps 1-4 + 6)
	@$(MAKE) install ENABLE_2FA=false

.PHONY: network
network: check-root ## [Step 1] Configure static networking and hostname
	@read -p "[?] Enter Node Hostname [$(DEFAULT_HOSTNAME)]: " in_host; \
	HOST_TO_USE=$${in_host:-$(DEFAULT_HOSTNAME)}; \
	read -p "[?] Enter Node IP Address [$(DEFAULT_IP)]: " in_ip; \
	IP_TO_USE=$${in_ip:-$(DEFAULT_IP)}; \
	./$(SCRIPTS_DIR)/01_setup_network.sh "$$IP_TO_USE" "$$HOST_TO_USE"

.PHONY: base
base: check-root ## [Step 2] Install base utilities, NFS shares, Kerberos & LDAP
	@./$(SCRIPTS_DIR)/02_install_base.sh

.PHONY: slurm
slurm: check-root ## [Step 3] Install SLURM client & munge authentication
	@./$(SCRIPTS_DIR)/03_install_slurm.sh

.PHONY: audit
audit: check-root ## [Step 4] Configure SSH session audit logger
	@./$(SCRIPTS_DIR)/04_install_audit_logger.sh

.PHONY: 2fa
2fa: check-root ## [Step 5] Install persistent 2FA Google Authenticator
	@./$(SCRIPTS_DIR)/05_install_2fa.sh

.PHONY: restrict-python
restrict-python: check-root ## [Step 6] Remove virtualenv/pip and restrict Python to root/cluster
	@./$(SCRIPTS_DIR)/06_restrict_python.sh

.PHONY: setup-tools
setup-tools: check-root ## [Step 7] Deploy/update all CLI tools from files/tools/ to /usr/local/bin
	@ENABLE_2FA="$(ENABLE_2FA)" ./$(SCRIPTS_DIR)/07_setup_tools.sh

.PHONY: set2fa
set2fa: ## Run 2FA interactive setup assistant for current user
	@if [ -x /usr/local/bin/set2fa ]; then \
		/usr/local/bin/set2fa; \
	else \
		./$(SCRIPTS_DIR)/05_install_2fa.sh; \
		/usr/local/bin/set2fa; \
	fi

.PHONY: resolv
resolv: check-root ## Write persistent static /etc/resolv.conf without touching IP/hostname
	@systemctl stop systemd-resolved systemd-networkd NetworkManager dhcpcd 2>/dev/null || true
	@systemctl disable systemd-resolved systemd-networkd NetworkManager dhcpcd 2>/dev/null || true
	@if [ -f /etc/dhcpcd.conf ] && ! grep -q "^nohook resolv.conf" /etc/dhcpcd.conf; then echo "nohook resolv.conf" >> /etc/dhcpcd.conf; fi
	@chattr -i /etc/resolv.conf 2>/dev/null || true
	@[ -L /etc/resolv.conf ] && rm -f /etc/resolv.conf || true
	@printf "search lps.ufrj.br\nnameserver 146.164.147.2\nnameserver 8.8.8.8\nnameserver 1.1.1.1\n" > /etc/resolv.conf
	@chmod 0644 /etc/resolv.conf
	@chattr +i /etc/resolv.conf 2>/dev/null || true
	@echo "✅ Persistent /etc/resolv.conf configured and locked (chattr +i)."

.PHONY: motd
motd: check-root ## Update welcome banner (MOTD)
	@mkdir -p /etc/update-motd.d
	@cp files/00-main-message /etc/update-motd.d/00-main-message
	@chmod +x /etc/update-motd.d/00-main-message
	@echo "✅ MOTD banner updated."

.PHONY: reboot
reboot: check-root ## Reboot the node to apply updates
	@echo "🔄 Rebooting machine..."
	@reboot

# ------------------------------------------------------------------------------
# Docker Validation Targets (Debian 13 amd64)
# ------------------------------------------------------------------------------
.PHONY: test-shell test-step test-all
test-shell: ## Launch interactive test shell in clean Debian 13 container
	@./$(TESTS_DIR)/test_in_docker.sh shell

test-step: ## Validate a single step in Debian 13 container (e.g. make test-step STEP=05)
	@./$(TESTS_DIR)/test_in_docker.sh $(or $(STEP),all)

test-all: ## Run the full validation matrix in a Debian 13 container
	@./$(TESTS_DIR)/test_in_docker.sh all
