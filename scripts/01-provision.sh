#!/usr/bin/env bash
# Run ONCE as root on a fresh Ubuntu 24.04 VPS, from the repo folder:
#   DOMAIN=203-0-113-7.sslip.io ./scripts/01-provision.sh     (DOMAIN optional: defaults to <public-ip>.sslip.io)
# Optional: SPA_PATH=/backend  (serve a built single-page app there)   INSTALL_NODE=1  (build the SPA on the server)
# Installs nginx + PHP-FPM + MySQL, creates a deploy user, a database + user, the nginx site, a dedicated FPM pool
# and the scheduler cron. No Redis, no Docker, no backups: add them if you need them.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
. "$HERE/scripts/lib.sh"
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
DOMAIN="$(detect_domain)"; echo ">> domain: $DOMAIN"
export DEBIAN_FRONTEND=noninteractive

echo ">> packages"
apt-get update -y
apt-get install -y nginx mysql-server git unzip rsync curl ca-certificates ufw certbot python3-certbot-nginx \
  php${PHP_VER}-fpm php${PHP_VER}-cli php${PHP_VER}-mysql php${PHP_VER}-mbstring php${PHP_VER}-xml php${PHP_VER}-gd \
  php${PHP_VER}-zip php${PHP_VER}-curl php${PHP_VER}-bcmath php${PHP_VER}-intl composer
php -r 'exit(version_compare(PHP_VERSION,"8.3.0",">=")?0:1);' || { echo "PHP < 8.3: add ppa:ondrej/php"; exit 1; }

if [ "${INSTALL_NODE:-0}" = 1 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
  npm install -g pnpm
fi

echo ">> swap (2G)"
if have_systemd && [ -z "$(swapon --show --noheadings)" ]; then
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo ">> deploy user"
id "$APP_USER" >/dev/null 2>&1 || adduser --disabled-password --gecos "" "$APP_USER"
usermod -aG www-data "$APP_USER"
if [ -f /root/.ssh/authorized_keys ] && [ ! -f "/home/$APP_USER/.ssh/authorized_keys" ]; then
  install -d -m 700 -o "$APP_USER" -g "$APP_USER" "/home/$APP_USER/.ssh"
  install -m 600 -o "$APP_USER" -g "$APP_USER" /root/.ssh/authorized_keys "/home/$APP_USER/.ssh/authorized_keys"
fi
install -d -o "$APP_USER" -g www-data -m 775 "$REPO_DIR" "$APP_DIR" "$APP_DIR/public"

echo ">> firewall (3306 stays closed)"
if have_systemd; then ufw allow OpenSSH && ufw allow 'Nginx Full' && ufw --force enable; fi

echo ">> MySQL database + user"
svc start mysql
if [ ! -f "$CRED_FILE" ]; then
  DB_PASS="$(openssl rand -hex 16)"
  mysql -e "CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
            CREATE USER IF NOT EXISTS '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASS';
            ALTER USER '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASS';
            GRANT ALL ON \`$DB_NAME\`.* TO '$DB_USER'@'localhost'; FLUSH PRIVILEGES;"
  ( umask 077; printf 'DB_DATABASE=%s\nDB_USERNAME=%s\nDB_PASSWORD=%s\nDOMAIN=%s\n' "$DB_NAME" "$DB_USER" "$DB_PASS" "$DOMAIN" > "$CRED_FILE" )
  echo ">> credentials saved to $CRED_FILE"
else
  echo ">> $CRED_FILE exists, keeping it"
fi
install -m 600 -o "$APP_USER" -g "$APP_USER" "$CRED_FILE" "/home/$APP_USER/app-credentials.env"

echo ">> PHP-FPM pool + ini"
POOLDIR=/etc/php/$PHP_VER/fpm/pool.d
[ -f $POOLDIR/www.conf ] && mv $POOLDIR/www.conf $POOLDIR/www.conf.disabled
sed -e "s#__APP_DIR__#$APP_DIR#g" -e "s#8\.3#$PHP_VER#g" "$HERE/conf/php-fpm-pool.conf" > $POOLDIR/app.conf
cp "$HERE/conf/php-app.ini" /etc/php/$PHP_VER/fpm/conf.d/90-app.ini
cp "$HERE/conf/php-app.ini" /etc/php/$PHP_VER/cli/conf.d/90-app.ini
php-fpm$PHP_VER -t
svc restart php$PHP_VER-fpm

echo ">> nginx site"
SPA_BLOCK=""
if [ -n "$SPA_PATH" ]; then
  SPA_BLOCK=$(printf '\n    # Built single-page app: refresh-safe routing\n    location = %s { return 301 %s/; }\n    location %s/ { try_files $uri %s/index.html; }\n' "$SPA_PATH" "$SPA_PATH" "$SPA_PATH" "$SPA_PATH")
fi
export DOMAIN APP_DIR SOCKET SPA_BLOCK
python3 - "$HERE/conf/nginx-site.conf" > /etc/nginx/sites-available/app <<'PY'
import os, sys
s = open(sys.argv[1]).read()
for k in ("DOMAIN", "APP_DIR", "SOCKET", "SPA_BLOCK"):
    s = s.replace("__%s__" % k, os.environ[k])
print(s, end="")
PY
ln -sf /etc/nginx/sites-available/app /etc/nginx/sites-enabled/app
rm -f /etc/nginx/sites-enabled/default
nginx -t
svc restart nginx

echo ">> scheduler cron (www-data, so file ownership stays consistent)"
echo "* * * * * www-data cd $APP_DIR && /usr/bin/php artisan schedule:run >> /dev/null 2>&1" > /etc/cron.d/laravel-app
chmod 644 /etc/cron.d/laravel-app

cat <<MSG

Provisioning done. Domain: $DOMAIN
Next: push the code ($APP_USER@host:$APP_DIR) with scripts/local-sync.sh, then run scripts/02-deploy-app.sh as $APP_USER.
MSG
