#!/usr/bin/env bash
# Идемпотентный деплой MIREA Wrapped API на шведскую ноду PixelVPN.
# Запуск на сервере: sudo ALLOWED_ORIGINS=https://mireastats.vercel.app bash deploy.sh
set -euo pipefail

APP=/opt/mirea-wrapped
ORIGIN=${ALLOWED_ORIGINS:-https://mireastats.vercel.app}
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
if [ -d "$SCRIPT_DIR/backend" ]; then
  SOURCE=$SCRIPT_DIR
else
  SOURCE=$(cd "$SCRIPT_DIR/../.." && pwd)
fi

if [ "$SOURCE" != "$APP" ]; then
  install -d -m 755 "$APP"
  cp -a "$SOURCE/backend" "$SOURCE/gen.py" "$SOURCE/wrapped.py" "$APP/"
  install -D -m 755 "$SCRIPT_DIR/deploy.sh" "$APP/deploy/sweden/deploy.sh"
fi
[ -f "$APP/backend/compose.yml" ] || { echo "Нет исходников в $APP"; exit 1; }
[ -f /etc/letsencrypt/live/ch.pixel-cloud.site/fullchain.pem ] || { echo "Нет сертификата ch.pixel-cloud.site"; exit 1; }

cd "$APP/backend"
umask 077
printf 'ALLOWED_ORIGINS=%s\n' "$ORIGIN" > .env
if command -v ufw >/dev/null 2>&1; then
  ufw allow 9443/tcp comment 'MIREA Wrapped API' >/dev/null
fi
docker compose -f compose.yml config -q
docker compose -f compose.yml build --pull api
docker compose -f compose.yml up -d --remove-orphans

for _ in $(seq 1 30); do
  if curl -ksSf https://127.0.0.1:9443/api/health -H 'Host: ch.pixel-cloud.site' | grep -q '"ok":true'; then
    docker compose -f compose.yml ps
    echo "OK: https://ch.pixel-cloud.site:9443/api"
    exit 0
  fi
  sleep 1
done

docker compose -f compose.yml logs --tail=80
echo "API не прошёл health-check" >&2
exit 1
