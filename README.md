# 🐳 Self-Hosting Obscribe with Docker

Deploy your own Obscribe instance with automatic SSL, MySQL, Redis, and background workers — all in one command.

## Prerequisites

- A Linux server (Ubuntu 22.04+ recommended) with Docker and Docker Compose v2
- A domain name with DNS pointing to your server's IP
- Ports 80 and 443 open on your firewall

## Quick Start

```bash
# 1. Clone the repo
git clone https://github.com/your-org/obscribe.git
cd obscribe

# 2. Run the setup script
bash setup.sh
```

The setup script will:
- Create your `.env` from the Docker template
- Ask for your domain name
- Generate a secure database password
- Build the Docker images
- Start all services
- Generate an application encryption key
- Run database migrations

**That's it.** Visit `https://your-domain.com` and create your account.

## Manual Setup

If you prefer to configure things manually:

```bash
# 1. Copy the Docker environment template
cp .env.docker .env

# 2. Edit .env — at minimum set these:
#    DOMAIN=your-domain.com
#    APP_URL=https://your-domain.com
#    DB_PASSWORD=<strong-random-password>

# 3. Build and start
docker compose up -d --build

# 4. Generate app key
docker compose exec app php artisan key:generate --force

# 5. Cache config
docker compose exec app php artisan config:cache
```

## Architecture

```
┌─────────────┐
│   Internet   │
└──────┬───────┘
       │ :80/:443
┌──────▼───────┐
│    Caddy     │  Auto-SSL (Let's Encrypt)
│  (reverse    │  Serves static files
│   proxy)     │  Routes PHP → app
└──────┬───────┘
       │ :9000
┌──────▼───────┐     ┌──────────┐     ┌──────────┐
│   PHP-FPM    │────▶│  MySQL   │     │  Redis   │
│   (Laravel)  │────▶│   8.4    │     │    7     │
└──────┬───────┘     └──────────┘     └──────────┘
       │                                    ▲
┌──────▼───────┐                            │
│ Queue Worker │────────────────────────────┘
│  (artisan)   │
└──────────────┘
```

| Service | Container | Purpose |
|---------|-----------|---------|
| `app` | `obscribe-app` | PHP-FPM serving the Laravel API + Vue SPA |
| `queue` | `obscribe-queue` | Background job processing |
| `caddy` | `obscribe-caddy` | Reverse proxy, auto-SSL, static file serving |
| `mysql` | `obscribe-mysql` | Primary database |
| `redis` | `obscribe-redis` | Cache, sessions, and queue broker |

## Common Commands

```bash
# View all service status
docker compose ps

# Follow logs (all services)
docker compose logs -f

# Follow logs (specific service)
docker compose logs -f app

# Run artisan commands
docker compose exec app php artisan <command>

# Access MySQL shell
docker compose exec mysql mysql -u obscribe -p obscribe

# Restart everything
docker compose restart

# Stop everything
docker compose down

# Stop and remove all data (⚠️ destructive)
docker compose down -v
```

## Updating

```bash
# Pull latest code
git pull

# Rebuild and restart (zero-downtime-ish)
docker compose up -d --build

# Run any new migrations
docker compose exec app php artisan migrate --force
```

## Configuration

### Email

Edit `.env` to configure outbound email (for verification, magic links, etc.):

```env
# SMTP
MAIL_MAILER=smtp
MAIL_HOST=smtp.mailgun.org
MAIL_PORT=587
MAIL_USERNAME=your-username
MAIL_PASSWORD=your-password
MAIL_FROM_ADDRESS=noreply@your-domain.com

# Or Resend
MAIL_MAILER=resend
RESEND_API_KEY=re_xxxxxxxxxxxx
```

After changing `.env`, recache the config:

```bash
docker compose exec app php artisan config:cache
docker compose restart app queue
```

### Custom Domain

The `DOMAIN` variable in `.env` controls both Caddy's SSL certificate and the app URL. Change it and rebuild:

```bash
# Edit .env: DOMAIN=new-domain.com, APP_URL=https://new-domain.com
docker compose up -d --build
```

### Backups

MySQL data persists in the `mysql-data` Docker volume. To back up:

```bash
# Dump database
docker compose exec mysql mysqldump -u obscribe -p obscribe > backup.sql

# Backup uploaded files
docker compose cp app:/var/www/html/storage/app ./backup-storage
```

## Troubleshooting

### SSL certificate not issuing
- Ensure DNS A record points to your server's public IP
- Ensure ports 80 and 443 are open (`ufw allow 80,443/tcp`)
- Check Caddy logs: `docker compose logs caddy`

### 502 Bad Gateway
- The PHP-FPM container may still be starting. Wait 30 seconds.
- Check app logs: `docker compose logs app`

### Database connection errors
- MySQL takes ~30 seconds to initialize on first run
- Check MySQL health: `docker compose ps mysql`
- Check MySQL logs: `docker compose logs mysql`

### Queue jobs not processing
- Check queue worker: `docker compose logs queue`
- Restart the queue: `docker compose restart queue`

## Security Notes

- **Zero-knowledge encryption**: Note content is encrypted client-side. The server (and anyone with database access) only sees ciphertext.
- **Auto-SSL**: Caddy automatically provisions and renews TLS certificates via Let's Encrypt.
- **Internal network**: Only Caddy is exposed to the internet. MySQL, Redis, and PHP-FPM are on an internal Docker network.
- **No root PHP**: PHP-FPM runs as `www-data`, not root.
