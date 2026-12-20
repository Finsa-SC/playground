#!/usr/bin/env bash
set -Eeuo pipefail

# Customer Portal deployment provisioning
# Safe to re-run: managed files and links are recreated deterministically.

if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: run this script as root (for example: sudo ./script.sh)." >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive

echo "[1/7] Installing web server and validation utility..."
apt-get update -qq
apt-get install -y -qq nginx curl

echo "[2/7] Creating the deployed release..."
install -d -o root -g root -m 0755 \
    /var/www/customer-portal/releases/2026.12.20/public

cat > /var/www/customer-portal/releases/2026.12.20/public/index.html <<'HTML'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Customer Portal</title>
</head>
<body>
  <main>
    <h1>Customer Portal</h1>
    <p>The customer portal deployment is online.</p>
    <small>Release: 2026.12.20</small>
  </main>
</body>
</html>
HTML

chown root:root /var/www/customer-portal/releases/2026.12.20/public/index.html
chmod 0644 /var/www/customer-portal/releases/2026.12.20/public/index.html

echo "[3/7] Preparing the active deployment path..."
install -d -o root -g root -m 0755 /var/www/customer-portal

# Deliberately reproduce a stale release pointer from an incomplete rollout.
# The target release directory does not exist.
ln -sfn /var/www/customer-portal/releases/2026.12.19 \
    /var/www/customer-portal/current

echo "[4/7] Installing the customer portal virtual host..."
cat > /etc/nginx/sites-available/customer-portal <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    server_name _;

    root /var/www/customer-portal/current/public;
    index index.html;

    access_log /var/log/nginx/customer-portal.access.log;
    error_log  /var/log/nginx/customer-portal.error.log warn;

    location / {
        try_files $uri $uri/ =404;
    }
}
NGINX

ln -sfn /etc/nginx/sites-available/customer-portal \
    /etc/nginx/sites-enabled/customer-portal

# Keep this lab's HTTP traffic on the managed virtual host.
if [[ -L /etc/nginx/sites-enabled/default || -e /etc/nginx/sites-enabled/default ]]; then
    rm -f /etc/nginx/sites-enabled/default
fi

echo "[5/7] Checking Nginx configuration..."
nginx -t

echo "[6/7] Enabling and starting Nginx..."
systemctl enable nginx
systemctl restart nginx

echo "[7/7] Validating the injected incident..."
sleep 1

if ! systemctl is-active --quiet nginx; then
    echo "HASIL BERBEDA DARI EKSPEKTASI: nginx tidak aktif." >&2
    systemctl --no-pager --full status nginx || true
    exit 1
fi

http_code="$(curl --silent --show-error --output /tmp/customer-portal-validation.body \
    --write-out '%{http_code}' --max-time 5 http://127.0.0.1/ || true)"

if [[ "$http_code" == "404" ]] &&
   ! grep -q "Customer Portal" /tmp/customer-portal-validation.body; then
    echo "SIAP DIPERBAIKI: Nginx aktif, tetapi Customer Portal menghasilkan HTTP 404."
    echo "Validasi: service=active, HTTP=${http_code}, expected_page=absent"
    exit 0
fi

echo "HASIL BERBEDA DARI EKSPEKTASI: kondisi insiden tidak cocok."
echo "Validasi: service=active, HTTP=${http_code:-request-failed}"
echo "Response body:"
cat /tmp/customer-portal-validation.body 2>/dev/null || true
exit 1
