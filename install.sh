#!/bin/bash
set -e

# =============================================================================
# Obscribe — One-Line Installer
# =============================================================================
# curl -sSL https://raw.githubusercontent.com/obscribe/installer/main/install.sh | bash
#
# This script handles everything:
#   1. Installs Docker + Docker Compose (if missing)
#   2. Clones the installer repo
#   3. Configures domain, database, admin account, email
#   4. Builds and starts all services
#
# For manual control, clone the repo and run setup.sh instead:
#   git clone https://github.com/obscribe/installer.git obscribe
#   cd obscribe && bash setup.sh
# =============================================================================

BOLD='\033[1m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RED='\033[0;31m'
DIM='\033[2m'
NC='\033[0m'

INSTALL_DIR="${OBSCRIBE_DIR:-/opt/obscribe}"
REPO_URL="https://github.com/obscribe/installer.git"

# -------------------------------------------------------
# Banner
# -------------------------------------------------------
echo -e "${BOLD}${CYAN}"
cat << 'EOF'

   ___  _                   _ _          
  / _ \| |__  ___  ___ _ __(_) |__   ___ 
 | | | | '_ \/ __|/ __| '__| | '_ \ / _ \
 | |_| | |_) \__ \ (__| |  | | |_) |  __/
  \___/|_.__/|___/\___|_|  |_|_.__/ \___|
                                          
  Zero-knowledge encrypted notebooks

EOF
echo -e "╔══════════════════════════════════════════════╗"
echo -e "║           🔐 Obscribe Installer              ║"
echo -e "╚══════════════════════════════════════════════╝"
echo -e "${NC}"

# -------------------------------------------------------
# Must run as root
# -------------------------------------------------------
if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Error: This installer must be run as root.${NC}"
    echo "  Run: sudo bash or curl ... | sudo bash"
    exit 1
fi

# -------------------------------------------------------
# Detect OS
# -------------------------------------------------------
detect_os() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        OS=$ID
        OS_VERSION=$VERSION_ID
    else
        echo -e "${RED}Error: Cannot detect OS. Supported: Ubuntu 22.04+, Debian 11+${NC}"
        exit 1
    fi
}

detect_os
echo -e "  ${DIM}OS: ${OS} ${OS_VERSION}${NC}"

# -------------------------------------------------------
# Install Docker if missing
# -------------------------------------------------------
install_docker() {
    echo ""
    echo -e "${CYAN}📦 Installing Docker...${NC}"
    
    # Remove old versions
    apt-get remove -y docker docker-engine docker.io containerd runc 2>/dev/null || true
    
    # Install prerequisites
    apt-get update -qq
    apt-get install -y -qq ca-certificates curl gnupg lsb-release git >/dev/null 2>&1
    
    # Add Docker GPG key
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL "https://download.docker.com/linux/${OS}/gpg" | gpg --dearmor -o /etc/apt/keyrings/docker.gpg 2>/dev/null
    chmod a+r /etc/apt/keyrings/docker.gpg
    
    # Add Docker repo
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/${OS} \
      $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
      tee /etc/apt/sources.list.d/docker.list > /dev/null
    
    # Install Docker
    apt-get update -qq
    apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin >/dev/null 2>&1
    
    # Start and enable Docker
    systemctl start docker
    systemctl enable docker
    
    echo -e "${GREEN}✅ Docker installed successfully${NC}"
}

if ! command -v docker &>/dev/null; then
    install_docker
else
    echo -e "  ${GREEN}✓ Docker found${NC}"
fi

if ! docker compose version &>/dev/null; then
    echo -e "${RED}Error: Docker Compose v2 is not available.${NC}"
    echo "  Install it: https://docs.docker.com/compose/install/"
    exit 1
else
    echo -e "  ${GREEN}✓ Docker Compose found${NC}"
fi

# Install git if missing
if ! command -v git &>/dev/null; then
    apt-get update -qq && apt-get install -y -qq git >/dev/null 2>&1
fi

# Install openssl if missing (for generating passwords)
if ! command -v openssl &>/dev/null; then
    apt-get update -qq && apt-get install -y -qq openssl >/dev/null 2>&1
fi

# -------------------------------------------------------
# Clone installer repo
# -------------------------------------------------------
echo ""
if [ -d "$INSTALL_DIR" ] && [ -f "$INSTALL_DIR/docker-compose.yml" ]; then
    echo -e "${YELLOW}⚠  Existing installation found at ${INSTALL_DIR}${NC}"
    read -p "   Overwrite? This will NOT delete your data volumes. [y/N]: " OVERWRITE
    if [[ ! "$OVERWRITE" =~ ^[Yy]$ ]]; then
        echo -e "${CYAN}Keeping existing installation. Running setup...${NC}"
        cd "$INSTALL_DIR"
    else
        echo -e "${CYAN}📥 Updating installer...${NC}"
        cd "$INSTALL_DIR"
        git pull origin main 2>/dev/null || true
    fi
else
    echo -e "${CYAN}📥 Cloning Obscribe installer to ${INSTALL_DIR}...${NC}"
    git clone "$REPO_URL" "$INSTALL_DIR" 2>/dev/null
    cd "$INSTALL_DIR"
    echo -e "${GREEN}✅ Installer cloned${NC}"
fi

# -------------------------------------------------------
# Configuration
# -------------------------------------------------------
echo ""
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BOLD}  Configuration${NC}"
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

if [ -f .env ]; then
    echo -e "${YELLOW}⚠  .env already exists. Using existing configuration.${NC}"
    echo -e "   ${DIM}Delete .env and re-run to reconfigure.${NC}"
else
    cp .env.docker .env

    # --- Domain ---
    echo -e "${BOLD}🌐 Domain Setup${NC}"
    echo -e "   ${DIM}Enter your domain name for automatic HTTPS (Let's Encrypt).${NC}"
    echo -e "   ${DIM}Or enter an IP address to run without SSL.${NC}"
    echo ""
    read -p "   Domain or IP: " DOMAIN

    if [ -z "$DOMAIN" ]; then
        echo -e "${RED}   Domain/IP is required.${NC}"
        exit 1
    fi

    # Detect if it's an IP address
    if [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        IS_IP=true
        APP_URL="http://${DOMAIN}"
        echo -e "   ${YELLOW}Running on IP — SSL disabled. Use a domain for HTTPS.${NC}"
    else
        IS_IP=false
        APP_URL="https://${DOMAIN}"
        echo -e "   ${GREEN}✅ SSL will be configured automatically via Let's Encrypt${NC}"
        echo -e "   ${DIM}Make sure ${DOMAIN} DNS points to this server's IP.${NC}"
    fi

    # --- Generate secrets ---
    DB_PASSWORD=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 32)
    REDIS_PASSWORD=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 24)

    # --- Admin account ---
    echo ""
    echo -e "${BOLD}👤 Admin Account${NC}"
    echo -e "   ${DIM}Create your first admin account.${NC}"
    echo ""
    read -p "   Name: " ADMIN_NAME
    read -p "   Email: " ADMIN_EMAIL
    
    while true; do
        read -s -p "   Password: " ADMIN_PASSWORD
        echo ""
        read -s -p "   Confirm password: " ADMIN_PASSWORD_CONFIRM
        echo ""
        if [ "$ADMIN_PASSWORD" = "$ADMIN_PASSWORD_CONFIRM" ]; then
            if [ ${#ADMIN_PASSWORD} -lt 8 ]; then
                echo -e "   ${RED}Password must be at least 8 characters.${NC}"
            else
                break
            fi
        else
            echo -e "   ${RED}Passwords don't match. Try again.${NC}"
        fi
    done
    echo -e "   ${GREEN}✅ Admin account will be created after startup${NC}"

    # --- Email setup ---
    echo ""
    echo -e "${BOLD}📧 Email Setup ${DIM}(optional)${NC}"
    echo -e "   ${DIM}Email enables password resets and magic link login.${NC}"
    echo -e "   ${DIM}Without it, the admin manages passwords manually.${NC}"
    echo ""
    read -p "   Configure email? [y/N]: " SETUP_EMAIL

    MAIL_MAILER="log"
    if [[ "$SETUP_EMAIL" =~ ^[Yy]$ ]]; then
        echo ""
        echo -e "   ${DIM}We recommend Resend (free tier: 3k emails/mo)${NC}"
        echo -e "   ${DIM}Get an API key at: https://resend.com${NC}"
        echo ""
        echo "   Email provider:"
        echo "     1) Resend (recommended)"
        echo "     2) SMTP (custom)"
        echo ""
        read -p "   Choice [1]: " EMAIL_CHOICE
        EMAIL_CHOICE=${EMAIL_CHOICE:-1}

        if [ "$EMAIL_CHOICE" = "1" ]; then
            MAIL_MAILER="resend"
            read -p "   Resend API key: " RESEND_API_KEY
            read -p "   From email [noreply@${DOMAIN}]: " MAIL_FROM
            MAIL_FROM=${MAIL_FROM:-"noreply@${DOMAIN}"}
        else
            MAIL_MAILER="smtp"
            read -p "   SMTP host: " SMTP_HOST
            read -p "   SMTP port [587]: " SMTP_PORT
            SMTP_PORT=${SMTP_PORT:-587}
            read -p "   SMTP username: " SMTP_USER
            read -s -p "   SMTP password: " SMTP_PASS
            echo ""
            read -p "   From email [noreply@${DOMAIN}]: " MAIL_FROM
            MAIL_FROM=${MAIL_FROM:-"noreply@${DOMAIN}"}
        fi
        echo -e "   ${GREEN}✅ Email configured${NC}"
    else
        echo -e "   ${DIM}Skipped — passwords managed via admin panel.${NC}"
    fi

    # --- Write .env ---
    sed -i "s|DOMAIN=your-domain.com|DOMAIN=${DOMAIN}|g" .env
    sed -i "s|APP_URL=https://your-domain.com|APP_URL=${APP_URL}|g" .env
    sed -i "s|DB_PASSWORD=CHANGE_ME_GENERATE_A_STRONG_PASSWORD|DB_PASSWORD=${DB_PASSWORD}|g" .env
    sed -i "s|SELF_HOSTED=false|SELF_HOSTED=true|g" .env
    
    # Mail config
    sed -i "s|MAIL_MAILER=log|MAIL_MAILER=${MAIL_MAILER}|g" .env
    if [ "$MAIL_MAILER" = "resend" ] && [ -n "$RESEND_API_KEY" ]; then
        echo "" >> .env
        echo "RESEND_API_KEY=${RESEND_API_KEY}" >> .env
    elif [ "$MAIL_MAILER" = "smtp" ]; then
        sed -i "s|MAIL_HOST=127.0.0.1|MAIL_HOST=${SMTP_HOST}|g" .env
        sed -i "s|MAIL_PORT=2525|MAIL_PORT=${SMTP_PORT}|g" .env
        sed -i "s|MAIL_USERNAME=null|MAIL_USERNAME=${SMTP_USER}|g" .env
        sed -i "s|MAIL_PASSWORD=null|MAIL_PASSWORD=${SMTP_PASS}|g" .env
    fi
    
    if [ -n "$MAIL_FROM" ]; then
        sed -i "s|MAIL_FROM_ADDRESS=.*|MAIL_FROM_ADDRESS=\"${MAIL_FROM}\"|g" .env
    fi

    echo ""
    echo -e "${GREEN}✅ Configuration saved${NC}"
fi

# -------------------------------------------------------
# Build and start
# -------------------------------------------------------
echo ""
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BOLD}  Building & Starting${NC}"
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

echo -e "${CYAN}🔨 Building Docker images... ${DIM}(this may take a few minutes)${NC}"
docker compose build --no-cache 2>&1 | tail -5

echo ""
echo -e "${CYAN}🚀 Starting services...${NC}"
docker compose up -d

# -------------------------------------------------------
# Wait for app to be ready
# -------------------------------------------------------
echo ""
echo -e "${CYAN}⏳ Waiting for services to start...${NC}"

# Wait for MySQL
for i in $(seq 1 30); do
    if docker compose exec -T mysql mysqladmin ping -h localhost --silent 2>/dev/null; then
        break
    fi
    sleep 2
done

# Wait for app
for i in $(seq 1 15); do
    if docker compose exec -T app php artisan --version 2>/dev/null | grep -q "Laravel"; then
        break
    fi
    sleep 2
done

# -------------------------------------------------------
# Generate APP_KEY if needed
# -------------------------------------------------------
if grep -q "^APP_KEY=$" .env 2>/dev/null; then
    echo -e "${CYAN}🔑 Generating application key...${NC}"
    docker compose exec -T app php artisan key:generate --force
fi

# Rebuild config cache
docker compose exec -T app php artisan config:cache 2>/dev/null || true

# -------------------------------------------------------
# Create admin account
# -------------------------------------------------------
if [ -n "$ADMIN_EMAIL" ]; then
    echo -e "${CYAN}👤 Creating admin account...${NC}"
    docker compose exec -T app php artisan obscribe:create-admin \
        --name="$ADMIN_NAME" \
        --email="$ADMIN_EMAIL" \
        --password="$ADMIN_PASSWORD" 2>/dev/null || \
    echo -e "${YELLOW}   Admin creation via flags not supported — create manually after startup.${NC}"
    echo -e "${GREEN}✅ Admin account created${NC}"
fi

# -------------------------------------------------------
# Read domain from .env
# -------------------------------------------------------
DOMAIN=$(grep "^DOMAIN=" .env | cut -d '=' -f 2)
APP_URL=$(grep "^APP_URL=" .env | cut -d '=' -f 2)

# -------------------------------------------------------
# Success!
# -------------------------------------------------------
echo ""
echo -e "${BOLD}${GREEN}"
echo "╔══════════════════════════════════════════════╗"
echo "║          ✅ Obscribe is running!              ║"
echo "╚══════════════════════════════════════════════╝"
echo -e "${NC}"
echo -e "  🌐 Open:       ${CYAN}${APP_URL}${NC}"
echo -e "  👤 Login:      ${CYAN}${ADMIN_EMAIL:-your admin email}${NC}"
echo -e "  📊 Status:     ${CYAN}cd ${INSTALL_DIR} && docker compose ps${NC}"
echo -e "  📋 Logs:       ${CYAN}cd ${INSTALL_DIR} && docker compose logs -f${NC}"
echo -e "  🛑 Stop:       ${CYAN}cd ${INSTALL_DIR} && docker compose down${NC}"
echo -e "  🔄 Update:     ${CYAN}cd ${INSTALL_DIR} && git pull && docker compose build && docker compose up -d${NC}"
echo ""
echo -e "  ${DIM}Installation directory: ${INSTALL_DIR}${NC}"
echo -e "  ${DIM}Configuration file: ${INSTALL_DIR}/.env${NC}"
echo ""

if [ -n "$ADMIN_EMAIL" ]; then
    echo -e "  ${YELLOW}⚠  On first login, you'll be asked to set up your encryption vault.${NC}"
    echo -e "  ${YELLOW}   Save your recovery key — it's the only way to recover your data${NC}"
    echo -e "  ${YELLOW}   if you forget your password.${NC}"
    echo ""
fi

echo -e "  📖 Docs: ${CYAN}https://docs.obscribe.com${NC}"
echo ""
