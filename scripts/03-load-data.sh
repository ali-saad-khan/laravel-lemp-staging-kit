#!/usr/bin/env bash
# Run as root after 02-deploy-app.sh.
#   ./scripts/03-load-data.sh --dump /root/dump.sql[.gz] [--skip-tables a,b] [--anonymize file.sql] [--uploads dir|zip:PATH_IN_ZIP:SRC.zip]
# Imports a mysqldump, optionally dropping the rows of huge tables you do not need on staging, runs your anonymise SQL,
# then migrates. Keep the dump OUTSIDE the web root and delete it afterwards.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
. "$HERE/scripts/lib.sh"
DUMP=""; SKIP=""; ANON=""; UPLOADS=""; UPLOADS_TO="public/uploads"
while [ $# -gt 0 ]; do case "$1" in
  --dump) DUMP="$2"; shift 2;; --skip-tables) SKIP="$2"; shift 2;; --anonymize) ANON="$2"; shift 2;;
  --uploads) UPLOADS="$2"; shift 2;; --uploads-to) UPLOADS_TO="$2"; shift 2;;
  *) echo "unknown arg $1"; exit 1;; esac; done
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
set -a; . "$CRED_FILE"; set +a
artisan() { sudo -u www-data php "$APP_DIR/artisan" "$@"; }

if [ -n "$DUMP" ]; then
  echo ">> import $DUMP (skipping rows of: ${SKIP:-none})"
  reader() { case "$DUMP" in *.gz) gzip -dc "$DUMP";; *) cat "$DUMP";; esac; }
  mysql -e "DROP DATABASE IF EXISTS \`$DB_DATABASE\`; CREATE DATABASE \`$DB_DATABASE\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
  # mysqldump writes a table's rows between DISABLE KEYS and ENABLE KEYS, possibly across many lines,
  # so drop that whole block instead of filtering single INSERT lines.
  reader | awk -v skip="$SKIP" '
    BEGIN{n=split(skip,a,","); for(i=1;i<=n;i++) if (a[i]!="") s["`" a[i] "`"]=1}
    skipping { if ($0 ~ /^\/\*!40000 ALTER TABLE .* ENABLE KEYS/) {skipping=0; print} ; next }
    /^\/\*!40000 ALTER TABLE .* DISABLE KEYS/ { t=$4; if (t in s) {skipping=1}; print; next }
    {print}' | mysql --max_allowed_packet=256M "$DB_DATABASE"
  if [ -n "$ANON" ]; then echo ">> anonymising with $ANON"; mysql --force "$DB_DATABASE" < "$ANON"; fi
  echo ">> migrate"
  artisan migrate --force
fi

if [ -n "$UPLOADS" ]; then
  echo ">> restoring uploads into $APP_DIR/$UPLOADS_TO"
  mkdir -p "$APP_DIR/$UPLOADS_TO"
  if [ -d "$UPLOADS" ]; then rsync -a "$UPLOADS"/ "$APP_DIR/$UPLOADS_TO"/
  else TMP="$(mktemp -d)"; unzip -q "$UPLOADS" -d "$TMP"; rsync -a "$TMP"/ "$APP_DIR/$UPLOADS_TO"/; rm -rf "$TMP"; fi
  chgrp -R www-data "$APP_DIR/$UPLOADS_TO"; chmod -R ug+rwX "$APP_DIR/$UPLOADS_TO"
fi
artisan config:clear >/dev/null
echo ">> done. Delete the dump file from this server now."
