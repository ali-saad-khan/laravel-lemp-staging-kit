#!/usr/bin/env bash
# Run as root once DNS (or the sslip.io name) points at this server:  EMAIL=you@example.com ./scripts/04-tls.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"; . "$HERE/scripts/lib.sh"
set -a; . "$CRED_FILE"; set +a
: "${EMAIL:?set EMAIL for the certificate registration}"
certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos -m "$EMAIL" --redirect
echo ">> https://$DOMAIN is live"
