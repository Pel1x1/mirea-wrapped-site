#!/usr/bin/env bash
# Закрытый HTTPS CONNECT-прокси: Швеция -> NL -> SSO МИРЭА.
set -euo pipefail

APP=/opt/mirea-egress-proxy
SWEDEN_IP=${SWEDEN_IP:-45.89.196.249}
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ -d "$SCRIPT_DIR/egress-proxy" ]; then SOURCE="$SCRIPT_DIR/egress-proxy"; else SOURCE=$(cd "$SCRIPT_DIR/../../backend/egress-proxy" && pwd); fi

install -d -m 755 "$APP"
cp -a "$SOURCE/." "$APP/"
ufw allow from "$SWEDEN_IP" to any port 18081 proto tcp comment 'MIREA SSO from Sweden' >/dev/null
cd "$APP"
docker compose -f compose.yml config -q
docker compose -f compose.yml build --pull
docker compose -f compose.yml up -d --remove-orphans

for _ in $(seq 1 20); do
  if curl -x http://127.0.0.1:18081 -sS -o /dev/null --max-time 10 https://sso.mirea.ru/; then
    docker compose -f compose.yml ps
    echo 'OK: MIREA egress proxy'
    exit 0
  fi
  sleep 1
done
docker compose -f compose.yml logs --tail=60
exit 1
