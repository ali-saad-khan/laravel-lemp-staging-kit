#!/usr/bin/env bash
# Run on YOUR machine:  APP_SRC=~/code/my-app VPS=deploy@host ./scripts/local-sync.sh [BUILD_CMD="pnpm build"]
# Optionally builds a front end locally, then rsyncs the app (no git, no CI) without touching the server's
# .env, storage/, vendor/ or any EXTRA_EXCLUDES you pass (space separated, e.g. "public/uploads").
set -euo pipefail
: "${APP_SRC:?set APP_SRC to the local Laravel app folder}"; : "${VPS:?set VPS=deploy@host}"
REMOTE_APP="${REMOTE_APP:-/var/www/app}"
[ -f "$APP_SRC/artisan" ] || { echo "APP_SRC=$APP_SRC is not a Laravel app"; exit 1; }
cd "$APP_SRC"
[ -z "${BUILD_CMD:-}" ] || { echo ">> $BUILD_CMD"; bash -c "$BUILD_CMD"; }
EXC=(); for e in ${EXTRA_EXCLUDES:-}; do EXC+=(--exclude "$e"); done
rsync -az --info=stats1 \
  --exclude '.git' --include '.env.example' --exclude '.env' --exclude '.env.*' --exclude 'node_modules' \
  --exclude 'vendor' --exclude 'storage' --exclude 'bootstrap/cache/*.php' --exclude 'public/storage' \
  --exclude '*.sql' --exclude '*.zip' "${EXC[@]}" ./ "$VPS:$REMOTE_APP/"
echo ">> done. On the server: sudo -u deploy bash scripts/02-deploy-app.sh"
