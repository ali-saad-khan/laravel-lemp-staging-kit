# shared helpers (sourced by the other scripts)
APP_USER="${APP_USER:-deploy}"
REPO_DIR="${REPO_DIR:-/var/www/app}"
APP_SUBDIR="${APP_SUBDIR:-}"                       # set if the Laravel app lives in a subfolder of the repo
APP_DIR="${APP_DIR:-$REPO_DIR${APP_SUBDIR:+/$APP_SUBDIR}}"
DB_NAME="${DB_NAME:-app}"
DB_USER="${DB_USER:-app}"
CRED_FILE="${CRED_FILE:-/root/app-credentials.env}"
SCHEME="${SCHEME:-https}"
SPA_PATH="${SPA_PATH:-}"                           # e.g. /backend to serve a built SPA with refresh-safe routing
PHP_VER="${PHP_VER:-8.3}"
SOCKET="/run/php/php${PHP_VER}-fpm-app.sock"

have_systemd() { [ -d /run/systemd/system ]; }
svc() { if have_systemd; then systemctl "$1" "$2"; else service "$2" "$1"; fi; }
detect_domain() {
  if [ -z "${DOMAIN:-}" ]; then
    local ip; ip=$(curl -4 -fsS --max-time 8 https://ifconfig.me || true)
    [ -n "$ip" ] || { echo "Set DOMAIN=your.host (could not detect the public IP)" >&2; exit 1; }
    DOMAIN="${ip//./-}.sslip.io"
  fi
  echo "$DOMAIN"
}
setenv() { # setenv FILE KEY VALUE : replace (or un-comment) KEY, else append
  local f="$1" k="$2" v="$3"
  if grep -qE "^#?[[:space:]]*${k}=" "$f"; then
    local esc; esc=$(printf '%s' "$v" | sed -e 's/[\/&|]/\\&/g')
    sed -i -E "s|^#?[[:space:]]*${k}=.*|${k}=${esc}|" "$f"
  else
    printf '%s=%s\n' "$k" "$v" >> "$f"
  fi
}
