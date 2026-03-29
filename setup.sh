#!/bin/bash
set -e

# =============================================================================
# Obscribe — First-Run Setup Script
# =============================================================================
# Run this once after cloning the repo to configure and launch Obscribe.
# Usage: bash setup.sh
# =============================================================================

BOLD='\033[1m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${BOLD}${CYAN}"
echo "╔══════════════════════════════════════════╗"
echo "║        🔐 Obscribe Docker Setup          ║"
echo "╚══════════════════════════════════════════╝"
echo -e "${NC}"

# -------------------------------------------------------
# Check prerequisites
# -------------------------------------------------------
if ! command -v docker &>/dev/null; then
    echo -e "${RED}Error: Docker is not installed.${NC}"
    echo "Install Docker: https://docs.docker.com/get-docker/"
    exit 1
fi

if ! docker compose version &>/dev/null; then
    echo -e "${RED}Error: Docker Compose v2 is not available.${NC}"
    exit 1
fi

# -------------------------------------------------------
# Create .env from template if needed
# -------------------------------------------------------
if [ -f .env ]; then
    echo -e "${YELLOW}⚠  .env already exists. Using existing configuration.${NC}"
    echo "   Delete .env and re-run setup.sh to reconfigure."
    echo ""
else
    cp .env.docker .env
    echo -e "${GREEN}✅ Created .env from template.${NC}"

    # Prompt for domain
    echo ""
    read -p "🌐 Enter your domain name (e.g., obscribe.example.com): " DOMAIN
    if [ -z "$DOMAIN" ]; then
        echo -e "${RED}Domain is required.${NC}"
        exit 1
    fi

    # Generate random DB password
    DB_PASSWORD=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 32)

    # Update .env
    sed -i.bak "s|DOMAIN=your-domain.com|DOMAIN=${DOMAIN}|g" .env
    sed -i.bak "s|APP_URL=https://your-domain.com|APP_URL=https://${DOMAIN}|g" .env
    sed -i.bak "s|DB_PASSWORD=CHANGE_ME_GENERATE_A_STRONG_PASSWORD|DB_PASSWORD=${DB_PASSWORD}|g" .env
    sed -i.bak "s|noreply@your-domain.com|noreply@${DOMAIN}|g" .env
    rm -f .env.bak

    echo -e "${GREEN}✅ Configured domain: ${DOMAIN}${NC}"
    echo -e "${GREEN}✅ Generated database password${NC}"
fi

# -------------------------------------------------------
# Build and start services
# -------------------------------------------------------
echo ""
echo -e "${CYAN}🔨 Building Docker images...${NC}"
echo "   This may take a few minutes on first run."
echo ""

docker compose build --no-cache

echo ""
echo -e "${CYAN}🚀 Starting services...${NC}"
docker compose up -d

# -------------------------------------------------------
# Wait for app to be ready
# -------------------------------------------------------
echo ""
echo -e "${CYAN}⏳ Waiting for services to be ready...${NC}"
sleep 10

# -------------------------------------------------------
# Generate APP_KEY if not set
# -------------------------------------------------------
if grep -q "APP_KEY=$" .env 2>/dev/null || grep -q "APP_KEY=\"\"" .env 2>/dev/null; then
    echo -e "${CYAN}🔑 Generating application key...${NC}"
    docker compose exec -T app php artisan key:generate --force
    echo -e "${GREEN}✅ Application key generated${NC}"
fi

# -------------------------------------------------------
# Rebuild config cache with new key
# -------------------------------------------------------
docker compose exec -T app php artisan config:cache 2>/dev/null || true

# -------------------------------------------------------
# Read domain from .env
# -------------------------------------------------------
DOMAIN=$(grep "^DOMAIN=" .env | cut -d '=' -f 2)

# -------------------------------------------------------
# Success!
# -------------------------------------------------------
echo ""
echo -e "${BOLD}${GREEN}"
echo "╔══════════════════════════════════════════╗"
echo "║         ✅ Obscribe is running!           ║"
echo "╚══════════════════════════════════════════╝"
echo -e "${NC}"
echo -e "  🌐 URL:     ${CYAN}https://${DOMAIN}${NC}"
echo -e "  📊 Status:  ${CYAN}docker compose ps${NC}"
echo -e "  📋 Logs:    ${CYAN}docker compose logs -f${NC}"
echo -e "  🛑 Stop:    ${CYAN}docker compose down${NC}"
echo ""
echo -e "${YELLOW}Note: SSL certificates are provisioned automatically by Caddy.${NC}"
echo -e "${YELLOW}Make sure your domain's DNS points to this server's IP.${NC}"
echo ""
