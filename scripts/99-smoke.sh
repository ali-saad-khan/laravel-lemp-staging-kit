#!/usr/bin/env bash
# Smoke test:  BASE=https://host PATHS="/ /about /backend/ /uploads/file.pdf" ./scripts/99-smoke.sh
# Optional login check: LOGIN_URL=/api/login LOGIN_BODY='{"email":"a@b.c","password":"x"}' LOGIN_EXPECT=success
set -uo pipefail
BASE="${BASE:?set BASE}"; PATHS="${PATHS:-/}"; fail=0
for p in $PATHS; do
  c=$(curl -sk -o /dev/null -w '%{http_code}' "$BASE$p")
  [ "$c" = 200 ] && echo "ok   $c $p" || { echo "FAIL $c (want 200) $p"; fail=1; }
done
if [ -n "${LOGIN_URL:-}" ]; then
  r=$(curl -sk -X POST "$BASE$LOGIN_URL" -H 'Accept: application/json' -H 'Content-Type: application/json' -d "${LOGIN_BODY:-{\}}")
  echo "$r" | grep -q "${LOGIN_EXPECT:-token}" && echo "ok   login" || { echo "FAIL login: $r" | cut -c1-120; fail=1; }
fi
exit $fail
