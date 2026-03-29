#!/bin/bash
set -e

echo "🔧 Obscribe entrypoint starting..."

# -------------------------------------------------------
# Wait for MySQL to be ready
# -------------------------------------------------------
if [ -n "$DB_HOST" ] && [ "$DB_CONNECTION" = "mysql" ]; then
    echo "⏳ Waiting for MySQL at ${DB_HOST}:${DB_PORT:-3306}..."
    max_tries=30
    count=0
    until mysqladmin ping -h "$DB_HOST" -P "${DB_PORT:-3306}" --silent 2>/dev/null; do
        count=$((count + 1))
        if [ $count -ge $max_tries ]; then
            echo "❌ MySQL did not become ready in time. Continuing anyway..."
            break
        fi
        echo "  Attempt $count/$max_tries — waiting 2s..."
        sleep 2
    done
    echo "✅ MySQL is ready."
fi

# -------------------------------------------------------
# Run migrations (skip if running as queue worker)
# -------------------------------------------------------
if [ "$1" != "queue" ]; then
    echo "🗄️  Running pending migrations..."
    php artisan migrate --force --no-interaction 2>/dev/null || echo "⚠️  Migration failed or already up to date."

    echo "⚡ Caching configuration..."
    php artisan config:cache 2>/dev/null || true
    php artisan route:cache 2>/dev/null || true
    php artisan view:cache 2>/dev/null || true
    php artisan event:cache 2>/dev/null || true

    echo "🔗 Creating storage link..."
    php artisan storage:link 2>/dev/null || true
fi

echo "🚀 Starting: $@"
exec "$@"
