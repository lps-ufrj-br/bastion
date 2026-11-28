# 📋 Proposta de Refatoração e Implementação: Login Node (Debian 13 Trixie + 2FA)

> **Documento de Especificação Técnica e Plano de Trabalho**  
> **Nó Alvo:** `login-server` (`login.lps.ufrj.br`)  
> **Sistema Operacional Alvo:** Debian GNU/Linux 13 (Trixie)  
> **Laboratório:** LPS / UFRJ (Cluster Caloba)

---

## 1. 🎯 Objetivos do Projeto

Modernizar e padronizar o repositório **`login-node`** trazendo a mesma maturidade, automação, resiliência e usabilidade desenvolvidas no repositório `workstation`, adicionando uma camada crítica de **Segurança com Autenticação em Dois Fatores (2FA - TOTP)** para o bastion SSH exposto à Internet.

### Pilares Fundamentais:
1. **Padronização com `workstation`**:
   - Automação via `Makefile` com menu interativo, cores e alvos modulares.
   - Parametrização desacoplada através de `config.env`.
   - Organização de diretórios em `scripts/`, `files/`, `tests/`.
   - Instalação 100% não-interativa (zero telas azuis do debconf para Kerberos e LDAP).
   - Montagens NFS resilientes com proteção contra travamento no boot (`_netdev,nofail`).
2. **Prompts Interativos Inteligentes no `sudo make install`**:
   - Solicita Nome da Máquina (`default: login-server`), Endereço IP (`default: 146.164.147.41`), Gateway, Máscara e IPs de Storage NFS, aceitando os defaults do `config.env` com um simples <kbd>Enter</kbd>.
3. **Autenticação em Dois Fatores (2FA Google Authenticator) Persistente**:
   - **Conta `cluster`:** 2FA **obrigatório**. Não loga via SSH sem a senha + código de 6 dígitos.
   - **Demais usuários (LDAP/Domínio):** **Opcional / Opt-in (`nullok`)**. Podem habilitar quando desejarem.
   - **Persistência Total no Storage Central:** Segredos armazenados em `/mnt/market_place/security/2fa/`. Se o servidor for formatado ou reinstalado, **o 2FA dos usuários e do admin permanece intacto**.
4. **Comando Global `set2fa` com Tutorial Integrado (em Inglês)**:
   - Assistente no terminal (como o `passwd`) que explica passo a passo como baixar o app (Android/iOS), exibe o QR Code em ASCII, mostra chaves de recuperação de emergência e valida o primeiro código antes de salvar.
5. **Validação Automatizada com Docker**:
   - Suíte de testes em contêiner **Debian 13 amd64** (`make test-all`, `make test-step`, `make test-shell`).

---

## 2. 🏗️ Arquitetura de Diretórios Proposta

```text
login-node/
├── .gitignore                      # Padrão para logs, temporários e .env locais
├── Makefile                        # Orquestrador com prompts interativos, install, step-by-step e testes
├── README.md                       # Documentação completa com badges do Debian 13 e guia de uso
├── PROPOSTA.md                     # Este documento de especificação e checklist de tasks
├── config.env                      # Variáveis de rede, IPs de storage, Kerberos, LDAP, SLURM
├── scripts/
│   ├── 01_setup_network.sh         # Rede estática Debian 13, hostname, sudoers NOPASSWD
│   ├── 02_install_base.sh          # Sysctl, NFS shares, silent Kerberos/LDAP & SSHD
│   ├── 03_install_slurm.sh         # SLURM client tools, munge key & sjstat
│   ├── 04_install_audit_logger.sh  # PAM SSH session logger (/var/log/ssh-auth)
│   └── 05_install_2fa.sh           # Instala libpam-google-authenticator, qrencode e configura PAM/SSHD
├── files/
│   ├── 00-main-message             # Banner MOTD de boas-vindas do login-server
│   ├── 60-lps-sshd.conf            # Drop-in SSH (/etc/ssh/sshd_config.d/) com KbdInteractive habilitado
│   ├── timesyncd.conf              # Sincronização NTP
│   ├── krb5.conf                   # Template estático do Kerberos (LPS.UFRJ.BR)
│   ├── nslcd.conf                  # Template estático do LDAP
│   ├── login-logger.sh             # Script de auditoria de conexões PAM
│   └── set2fa                      # Utilitário CLI com tutorial interativo em inglês
└── tests/
    └── test_in_docker.sh           # Validador automatizado em container Docker Debian 13 (Trixie)
```

---

## 3. ⚙️ Detalhamento dos Componentes

### 3.1. Experiência de Instalação (`sudo make install`)
Ao disparar `sudo make install`, o instalador apresenta prompts interativos com os valores do `config.env` como sugestão padrão:

```text
==============================================================================
🚀 Starting Full Login Node Setup (Debian 13)
==============================================================================
[?] Enter Node Hostname [default: login-server]: 
[?] Enter Node IP Address [default: 146.164.147.41]: 
[?] Enter Gateway IP [default: 146.164.147.1]: 
[?] Enter Subnet Netmask CIDR [default: 24]: 
[?] Enter Primary DNS Server [default: 146.164.147.2]: 
[?] Enter Storage01 / Market Place NFS IP [default: 10.1.1.202]: 

------------------------------------------------------------------------------
📋 Configuration Summary:
   Hostname     : login-server
   IP / Netmask : 146.164.147.41/24
   Gateway      : 146.164.147.1
   DNS          : 146.164.147.2
   Storage NFS  : 10.1.1.202
------------------------------------------------------------------------------
```

---

### 3.2. Políticas e Regras do 2FA no PAM (`/etc/pam.d/sshd`)
O arquivo `/etc/pam.d/sshd` recebe regras condicionais que diferenciam o administrador `cluster` dos demais usuários do laboratório:

```text
# 1. Autenticação primária de senha (Kerberos / LDAP / Local)
@include common-auth

# 2. Conta administrativa 'cluster': 2FA ESTRITO (sem nullok)
auth [default=1 success=ignore] pam_succeed_if.so user = cluster
auth required pam_google_authenticator.so secret=/mnt/market_place/security/2fa/${USER}.google_authenticator

# 3. Demais contas do domínio: 2FA OPCIONAL (nullok)
auth [default=1 success=ignore] pam_succeed_if.so user != cluster
auth required pam_google_authenticator.so secret=/mnt/market_place/security/2fa/${USER}.google_authenticator nullok
```

- **Resiliência pós-formatação:** Como o parâmetro `secret` aponta para `/mnt/market_place/security/2fa/`, os dados persistem em storage físico externo tolerante a falhas do host `login`.
- **Prevenção de Lockout na Instalação:** Se o arquivo `/mnt/market_place/security/2fa/cluster.google_authenticator` ainda não existir ao rodar `make install`, o assistente `set2fa` é invocado automaticamente no terminal para o administrador escanear o QR Code antes da reinicialização do nó.

---

### 3.3. Utilitário Global `set2fa` (Tutorial Interativo em Inglês)
Instalado em `/usr/local/bin/set2fa` (com link simbólico `setup-2fa`), este assistente guia o usuário no terminal:

```text
==============================================================================
🔐 LPS / UFRJ - Two-Factor Authentication (2FA) Setup Assistant
==============================================================================

Two-Factor Authentication adds an extra layer of security to your account on
login.lps.ufrj.br. Whenever you connect via SSH, you will be prompted for:
  1. Your Kerberos/LDAP password
  2. A 6-digit verification code generated on your phone

------------------------------------------------------------------------------
📱 Step 1: Install an Authenticator App on Your Phone
------------------------------------------------------------------------------
If you don't already have an authenticator app installed, download one:

  • Google Authenticator:
      - Android (Play Store): https://play.google.com/store/apps/details?id=com.google.android.apps.authenticator2
      - iOS (App Store)     : https://apps.apple.com/app/google-authenticator/id388497605
  • Compatible alternatives: Microsoft Authenticator, Aegis (Android), 2FAS, Bitwarden, 1Password.

------------------------------------------------------------------------------
📷 Step 2: Link Your Account
------------------------------------------------------------------------------
1. Open your authenticator app on your smartphone.
2. Tap the '+' button to add a new account.
3. Choose 'Scan a QR code' and point your camera at the QR code below:

[ ████████████████████████████████████████████████████████████ ]
[ ████████████████  QR CODE (ASCII) RENDERED HERE  ███████████ ]
[ ████████████████████████████████████████████████████████████ ]

💡 If you cannot scan the QR code, manually enter this Secret Key:
   Secret Key: ABCD EFGH IJKL MNOP QRST UVWX

Account Label: login.lps.ufrj.br (your_username)

------------------------------------------------------------------------------
⚠️ Step 3: Emergency Recovery Codes
------------------------------------------------------------------------------
If you lose access to your phone, use one of these single-use scratch codes:
   • 12345678
   • 87654321
   • 23456789
   • 98765432
   • 34567890
Please save these codes in a secure location (e.g. password manager, printed paper).

------------------------------------------------------------------------------
🧪 Step 4: Verification
------------------------------------------------------------------------------
Enter the 6-digit code shown in your app to confirm setup: 481029
✅ Verification successful! 2FA is now active for your account.
```

---

## 4. 📝 Checklist de Tarefas (Tasks)

- [x] **Task 1: Ajustar `config.env` com defaults atualizados**
  - [x] Definir `NODE_HOSTNAME="login-server"`.
  - [x] Garantir variáveis de diretório do 2FA (`NFS_2FA_DIR="/mnt/market_place/security/2fa"`).
- [x] **Task 2: Criar utilitário `files/set2fa`**
  - [x] Implementar tutorial em inglês, renderização de QR Code em ASCII via `qrencode` e validação do token do usuário.
  - [x] Configurar para salvar segredos com permissão `0600` no diretório compartilhado.
- [x] **Task 3: Implementar `scripts/05_install_2fa.sh`**
  - [x] Instalar pacotes `libpam-google-authenticator` e `qrencode`.
  - [x] Criar diretório no marketplace com permissão `1777`.
  - [x] Atualizar drop-in do SSH (`60-lps-sshd.conf`) para `KbdInteractiveAuthentication yes`.
  - [x] Aplicar regras condicionais no `/etc/pam.d/sshd`.
  - [x] Copiar `files/set2fa` para `/usr/local/bin/` e gerar symlink `/usr/local/bin/setup-2fa`.
- [x] **Task 4: Atualizar `Makefile` com Prompts Interativos e Novos Alvos**
  - [x] Modificar `make install` e `make network` para perguntar Hostname (default: `login-server`), IP, Gateway, etc.
  - [x] Adicionar alvo isolado `sudo make 2fa`.
  - [x] Integrar chamada de validação do 2FA para o usuário `cluster` no final do `make install`.
- [x] **Task 5: Atualizar Suíte de Testes `tests/test_in_docker.sh`**
  - [x] Incluir o Step 05 (validação de instalação de pacotes 2FA, arquivos de configuração do PAM e binário `set2fa`).
- [x] **Task 6: Atualizar Documentação (`README.md`)**
  - [x] Atualizar badges, instruções de uso dos novos alvos do `Makefile`, e guia explicativo do 2FA para usuários e administradores.
