#!/usr/bin/env bash
# Run on the Mac. Copies the dashboard's .env and the Google OAuth client to
# the server over SSH, readable only by the services that need them. Nothing
# secret is written to this repo or printed.
#
#   deploy/push-secrets.sh
#
# Reads ~/daytrader/.env and ~/daytrader/.oauth
# (CLIENT_ID=..., CLIENT_SECRET=..., ALLOWED_EMAIL=... the Google address allowed in).
# Connects with EC2 Instance Connect: a throwaway key valid for 60 seconds.
set -euo pipefail

AWS_PROFILE="${AWS_PROFILE:-boynamedcrow}"
REGION="${REGION:-us-east-2}"
INSTANCE_ID="${INSTANCE_ID:-i-0b64260068bec4110}"
SSH_USER="${SSH_USER:-ubuntu}"
ENV_FILE="${ENV_FILE:-$HOME/daytrader/.env}"
OAUTH_FILE="${OAUTH_FILE:-$HOME/daytrader/.oauth}"
export AWS_PROFILE

[ -f "$ENV_FILE" ] || { echo "missing $ENV_FILE"; exit 1; }
[ -f "$OAUTH_FILE" ] || { echo "missing $OAUTH_FILE"; exit 1; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
ssh-keygen -q -t ed25519 -N '' -f "$tmp/key"
host="$(aws ec2 describe-instances --region "$REGION" --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)"
aws ec2-instance-connect send-ssh-public-key --region "$REGION" --instance-id "$INSTANCE_ID" \
  --instance-os-user "$SSH_USER" --ssh-public-key "file://$tmp/key.pub" >/dev/null

client_id="$(sed -n 's/^CLIENT_ID=//p' "$OAUTH_FILE" | tr -d '"'\'' ')"
client_secret="$(sed -n 's/^CLIENT_SECRET=//p' "$OAUTH_FILE" | tr -d '"'\'' ')"
ALLOWED_EMAIL="${ALLOWED_EMAIL:-$(sed -n 's/^ALLOWED_EMAIL=//p' "$OAUTH_FILE" | tr -d '"'\'' ')}"
[ -n "$client_id" ] && [ -n "$client_secret" ] && [ -n "$ALLOWED_EMAIL" ] || { echo "CLIENT_ID, CLIENT_SECRET or ALLOWED_EMAIL missing in $OAUTH_FILE"; exit 1; }
{
  printf 'OAUTH2_PROXY_CLIENT_ID=%s\n' "$client_id"
  printf 'OAUTH2_PROXY_CLIENT_SECRET=%s\n' "$client_secret"
  printf 'OAUTH2_PROXY_COOKIE_SECRET=%s\n' "$(openssl rand -hex 16)"
} > "$tmp/secrets.env"
printf '%s\n' "$ALLOWED_EMAIL" > "$tmp/allowed-emails.txt"
cp "$ENV_FILE" "$tmp/daytrader.env"
chmod 600 "$tmp"/*.env "$tmp/allowed-emails.txt"

ssh_opts=(-i "$tmp/key" -o StrictHostKeyChecking=accept-new -o IdentitiesOnly=yes)
scp -q "${ssh_opts[@]}" "$tmp/secrets.env" "$tmp/allowed-emails.txt" "$tmp/daytrader.env" "$SSH_USER@$host:/tmp/"
ssh "${ssh_opts[@]}" "$SSH_USER@$host" 'set -e
  sudo install -d -m 750 -o root -g oauth2-proxy /etc/oauth2-proxy
  sudo install -m 640 -o root -g oauth2-proxy /tmp/secrets.env /etc/oauth2-proxy/secrets.env
  sudo install -m 640 -o root -g oauth2-proxy /tmp/allowed-emails.txt /etc/oauth2-proxy/allowed-emails.txt
  sudo install -m 600 -o daytrader -g daytrader /tmp/daytrader.env /opt/daytrader/.env
  shred -u /tmp/secrets.env /tmp/allowed-emails.txt /tmp/daytrader.env
  sudo systemctl restart daytrader.service
  sudo systemctl enable --now oauth2-proxy.service
  sudo systemctl restart oauth2-proxy.service'
echo "Secrets installed and services restarted."
