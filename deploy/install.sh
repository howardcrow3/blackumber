#!/usr/bin/env bash
# Install or update the DayTrader dashboard on the server. Run as root on the
# server (Ubuntu): sudo bash install.sh. Safe to run again: it updates in place.
# It installs no secrets; run deploy/push-secrets.sh from the Mac for those.
set -euo pipefail

DAYTRADER_REPO="${DAYTRADER_REPO:-https://github.com/howardcrow3/DayTrader.git}"
DAYTRADER_BRANCH="${DAYTRADER_BRANCH:-claude/project-thread-cohpay}"
OAUTH2_PROXY_VERSION="${OAUTH2_PROXY_VERSION:-v7.15.6}"
HERE="$(cd "$(dirname "$0")" && pwd)"

apt-get update -q
apt-get install -y -q git python3-venv python3-pip nginx certbot python3-certbot-nginx curl

# Service users without logins.
id daytrader >/dev/null 2>&1 || useradd --system --home /opt/daytrader --shell /usr/sbin/nologin daytrader
id oauth2-proxy >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin oauth2-proxy

# App code.
if [ -d /opt/daytrader/.git ]; then
  git -c safe.directory=/opt/daytrader -C /opt/daytrader fetch -q origin "$DAYTRADER_BRANCH"
  git -c safe.directory=/opt/daytrader -C /opt/daytrader checkout -q -B "$DAYTRADER_BRANCH" FETCH_HEAD
else
  git clone -q --branch "$DAYTRADER_BRANCH" "$DAYTRADER_REPO" /opt/daytrader
fi
mkdir -p /opt/daytrader/data
python3 -m venv /opt/daytrader/.venv
/opt/daytrader/.venv/bin/pip install -q --upgrade pip
/opt/daytrader/.venv/bin/pip install -q -r /opt/daytrader/requirements.txt
chown -R daytrader:daytrader /opt/daytrader
[ -f /opt/daytrader/.env ] && chmod 600 /opt/daytrader/.env

# oauth2-proxy binary from the project's GitHub release, checksum verified.
if ! /usr/local/bin/oauth2-proxy --version 2>/dev/null | grep -q "${OAUTH2_PROXY_VERSION#v}"; then
  tmp="$(mktemp -d)"
  name="oauth2-proxy-${OAUTH2_PROXY_VERSION}.linux-amd64"
  base="https://github.com/oauth2-proxy/oauth2-proxy/releases/download/${OAUTH2_PROXY_VERSION}"
  curl -fsSL -o "$tmp/$name.tar.gz" "$base/$name.tar.gz"
  curl -fsSL -o "$tmp/sum.txt" "$base/$name.tar.gz-sha256sum.txt"
  (cd "$tmp" && sha256sum -c sum.txt)
  tar -xzf "$tmp/$name.tar.gz" -C "$tmp"
  install -m 755 "$tmp/$name/oauth2-proxy" /usr/local/bin/oauth2-proxy
  rm -rf "$tmp"
fi
install -d -m 750 -o root -g oauth2-proxy /etc/oauth2-proxy
install -m 640 -o root -g oauth2-proxy "$HERE/oauth2-proxy.cfg" /etc/oauth2-proxy/oauth2-proxy.cfg
# Landing page shown before sign-in: kept in the DayTrader repo, used here as oauth2-proxy's sign-in template.
install -d -m 750 -o root -g oauth2-proxy /etc/oauth2-proxy/templates
if [ -f /opt/daytrader/dashboard/welcome.html ]; then
  install -m 640 -o root -g oauth2-proxy /opt/daytrader/dashboard/welcome.html /etc/oauth2-proxy/templates/sign_in.html
else
  rm -f /etc/oauth2-proxy/templates/sign_in.html  # older DayTrader branch: oauth2-proxy's own sign-in page
fi

# systemd services.
install -m 644 "$HERE/systemd/daytrader.service" /etc/systemd/system/daytrader.service
install -m 644 "$HERE/systemd/oauth2-proxy.service" /etc/systemd/system/oauth2-proxy.service
systemctl daemon-reload
systemctl enable --now daytrader.service
systemctl restart daytrader.service
if [ -f /etc/oauth2-proxy/secrets.env ] && [ -f /etc/oauth2-proxy/allowed-emails.txt ]; then
  systemctl enable --now oauth2-proxy.service
  systemctl restart oauth2-proxy.service
else
  echo "oauth2-proxy not started yet: run deploy/push-secrets.sh from the Mac first."
fi

# nginx site (only this site's file; other sites untouched). Keep certbot's
# 443 block if it already exists.
if ! grep -q "managed by Certbot" /etc/nginx/sites-available/blackumber.com 2>/dev/null; then
  install -m 644 "$HERE/nginx/blackumber.com.conf" /etc/nginx/sites-available/blackumber.com
fi
# Linked as zz-* so it sorts last: nginx uses the first-loaded port-80 site as
# the default for requests by IP, and that must stay the existing site.
rm -f /etc/nginx/sites-enabled/blackumber.com
ln -sf /etc/nginx/sites-available/blackumber.com /etc/nginx/sites-enabled/zz-blackumber.com
nginx -t
systemctl reload nginx

echo "Installed. For HTTPS (after DNS points here):"
echo "  certbot --nginx -d blackumber.com -d www.blackumber.com --redirect"
