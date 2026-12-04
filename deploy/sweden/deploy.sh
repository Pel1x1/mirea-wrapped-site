#!/usr/bin/env bash
# Идемпотентный деплой MIREA Wrapped API на шведскую ноду PixelVPN.
# Запуск на сервере: sudo ALLOWED_ORIGINS=https://mireastats.vercel.app bash deploy.sh
set -euo pipefail

APP=/opt/mirea-wrapped
ORIGIN=${ALLOWED_ORIGINS:-https://mireastats.vercel.app}
API_DOMAIN=${API_DOMAIN:-se.pixel-cloud.site}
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

if [ ! -f "/etc/letsencrypt/live/$API_DOMAIN/fullchain.pem" ]; then
  certbot certonly --standalone --non-interactive --agree-tos --register-unsafely-without-email \
    --key-type ecdsa --keep-until-expiring -d "$API_DOMAIN"
fi

cd "$APP/backend"
umask 077
printf 'ALLOWED_ORIGINS=%s\n' "$ORIGIN" > .env
if command -v ufw >/dev/null 2>&1; then
  ufw allow 9443/tcp comment 'MIREA Wrapped API' >/dev/null
fi
docker compose -f compose.yml config -q
docker compose -f compose.yml build --pull api
docker compose -f compose.yml up -d --remove-orphans

# Публичный API идёт через штатный HTTPS :443 шведской ноды. Нестандартные
# порты часто блокируются мобильными сетями и локальными VPN.
PROXY=/opt/pixelvpn/proxy
if ! grep -q 'MIREA_WRAPPED_API' "$PROXY/nginx.conf"; then
  awk '
    /server_name ch\.pixel-cloud\.site;/ { target=1 }
    target && /^}/ && !done {
      print "    # MIREA_WRAPPED_API"
      print "    location /mirea-api/ {"
      print "        proxy_pass http://127.0.0.1:18080/api/;"
      print "        proxy_http_version 1.1;"
      print "        proxy_set_header Host $host;"
      print "        proxy_set_header X-Real-IP $remote_addr;"
      print "        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;"
      print "        proxy_set_header X-Forwarded-Proto https;"
      print "        proxy_connect_timeout 15s;"
      print "        proxy_read_timeout 190s;"
      print "    }"
      done=1; target=0
    }
    { print }
  ' "$PROXY/nginx.conf" > "$PROXY/nginx.conf.new"
  docker run --rm --network host \
    -v "$PROXY/nginx.conf.new:/etc/nginx/conf.d/default.conf:ro" \
    -v /etc/letsencrypt:/etc/letsencrypt:ro \
    -v /dev/shm:/dev/shm:rw nginx:1.27-alpine nginx -t
  mv "$PROXY/nginx.conf.new" "$PROXY/nginx.conf"
fi
if ! grep -q 'MIREA_WRAPPED_SERVER' "$PROXY/nginx.conf"; then
  awk -v domain="$API_DOMAIN" '
    /^server \{/ { servers++ }
    servers == 3 && !done {
      print "# MIREA_WRAPPED_SERVER"
      print "server {"
      print "    server_name " domain ";"
      print "    listen unix:/dev/shm/nginx.sock ssl proxy_protocol;"
      print "    http2 on;"
      print "    ssl_certificate /etc/letsencrypt/live/" domain "/fullchain.pem;"
      print "    ssl_certificate_key /etc/letsencrypt/live/" domain "/privkey.pem;"
      print "    root /var/www/site;"
      print "    index index.html;"
      print "    add_header X-Robots-Tag \"noindex, nofollow\" always;"
      print "    location /mirea-api/ {"
      print "        proxy_pass http://127.0.0.1:18080/api/;"
      print "        proxy_http_version 1.1;"
      print "        proxy_set_header Host $host;"
      print "        proxy_set_header X-Real-IP $remote_addr;"
      print "        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;"
      print "        proxy_set_header X-Forwarded-Proto https;"
      print "        proxy_connect_timeout 15s;"
      print "        proxy_read_timeout 190s;"
      print "    }"
      print "}"
      done=1
    }
    { print }
  ' "$PROXY/nginx.conf" > "$PROXY/nginx.conf.new"
  docker run --rm --network host \
    -v "$PROXY/nginx.conf.new:/etc/nginx/conf.d/default.conf:ro" \
    -v /etc/letsencrypt:/etc/letsencrypt:ro \
    -v /dev/shm:/dev/shm:rw nginx:1.27-alpine nginx -t
  mv "$PROXY/nginx.conf.new" "$PROXY/nginx.conf"
fi
docker exec pixelvpn-nginx nginx -t
# nginx.conf подключён bind-mount-ом как файл. После атомарной замены нужен
# recreate контейнера, иначе Docker продолжит держать старый inode.
docker compose --project-directory "$PROXY" up -d --force-recreate nginx

for _ in $(seq 1 30); do
  if curl -ksSf https://127.0.0.1:9443/api/health -H 'Host: ch.pixel-cloud.site' | grep -q '"ok":true'; then
    docker compose -f compose.yml ps
    curl -ksSf --resolve "$API_DOMAIN:443:127.0.0.1" "https://$API_DOMAIN/mirea-api/health" | grep -q '"ok":true'
    echo "OK: https://$API_DOMAIN/mirea-api"
    exit 0
  fi
  sleep 1
done

docker compose -f compose.yml logs --tail=80
echo "API не прошёл health-check" >&2
exit 1
