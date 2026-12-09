#!/usr/bin/env bash
# Run as the deploy user:  sudo -u deploy bash scripts/02-deploy-app.sh   (idempotent, safe for every update)
#   SRC=local (default): code already in $APP_DIR (pushed by local-sync.sh)    SRC=git REPO_URL=... : clone / pull
# Env overrides: put KEY=VALUE lines in a file and pass ENV_FILE=/path/to/overrides.env (see examples/).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
CRED_FILE="${CRED_FILE:-$HOME/app-credentials.env}"
. "$HERE/scripts/lib.sh"
umask 002
SRC="${SRC:-local}"
[ -r "$CRED_FILE" ] || { echo "cannot read $CRED_FILE (01-provision.sh creates it)"; exit 1; }
set -a; . "$CRED_FILE"; set +a

if [ "$SRC" = git ]; then
  : "${REPO_URL:?set REPO_URL}"
  if [ -d "$REPO_DIR/.git" ]; then git -C "$REPO_DIR" pull --ff-only; else git clone --branch "${BRANCH:-main}" "$REPO_URL" "$REPO_DIR"; fi
fi
[ -f "$APP_DIR/artisan" ] || { echo "no Laravel app at $APP_DIR"; exit 1; }
cd "$APP_DIR"

echo ">> composer"
composer install --no-dev -o --no-interaction

echo ">> .env"
[ -f .env ] || cp .env.example .env
URL="$SCHEME://${DOMAIN:?DOMAIN missing in credentials}"
setenv .env APP_ENV staging
setenv .env APP_DEBUG false
setenv .env APP_URL "$URL"
setenv .env DB_CONNECTION mysql
setenv .env DB_HOST 127.0.0.1
setenv .env DB_PORT 3306
setenv .env DB_DATABASE "$DB_DATABASE"
setenv .env DB_USERNAME "$DB_USERNAME"
setenv .env DB_PASSWORD "$DB_PASSWORD"
if [ -n "${ENV_FILE:-}" ]; then   # app-specific values, with $URL available as {{URL}}
  while IFS= read -r line; do
    case "$line" in ''|\#*) continue;; esac
    case "$line" in -*) sed -i -E "s|^${line#-}=|# ${line#-}=|" .env; continue;; esac   # "-KEY" comments KEY out
    setenv .env "${line%%=*}" "$(printf '%s' "${line#*=}" | sed "s#{{URL}}#$URL#g")"
  done < "$ENV_FILE"
fi
grep -qE '^APP_KEY=.+' .env || php artisan key:generate --force
chmod 640 .env; chgrp www-data .env 2>/dev/null || true

echo ">> directories + permissions"
mkdir -p storage/app/public storage/framework/{cache/data,sessions,views,testing} storage/logs bootstrap/cache
for d in storage bootstrap/cache ${WRITABLE_DIRS:-}; do
  mkdir -p "$d"; chgrp -R www-data "$d" 2>/dev/null || true; chmod -R ug+rwX "$d"
  find "$d" -type d -exec chmod g+s {} + 2>/dev/null || true
done
[ -e public/storage ] || php artisan storage:link

if [ -n "${POST_DEPLOY_CMD:-}" ]; then echo ">> $POST_DEPLOY_CMD"; bash -c "$POST_DEPLOY_CMD"; fi

echo ">> caches: views only. NEVER config:cache if any code calls env() outside config/"
php artisan config:clear >/dev/null
php artisan route:clear  >/dev/null
php artisan view:clear   >/dev/null
php artisan view:cache

echo ">> done. Reload PHP-FPM to reset OPcache:  sudo systemctl reload php${PHP_VER}-fpm"
