#!/usr/bin/env bash
# Run on the Mac: set the Google address allowed to sign in, and the SEC
# contact the insider feed sends, on the server. Nothing is stored locally.
#
#   bash ~/blackumber/deploy/set-email.sh "Your Name" you@gmail.com
set -euo pipefail

NAME="${1:?usage: set-email.sh \"Your Name\" you@gmail.com}"
EMAIL="${2:?usage: set-email.sh \"Your Name\" you@gmail.com}"
AWS_PROFILE="${AWS_PROFILE:-boynamedcrow}"
REGION="${REGION:-us-east-2}"
INSTANCE_ID="${INSTANCE_ID:-i-0b64260068bec4110}"
export AWS_PROFILE

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
ssh-keygen -q -t ed25519 -N '' -f "$tmp/key"
host="$(aws ec2 describe-instances --region "$REGION" --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)"
aws ec2-instance-connect send-ssh-public-key --region "$REGION" --instance-id "$INSTANCE_ID" \
  --instance-os-user ubuntu --ssh-public-key "file://$tmp/key.pub" >/dev/null

printf '%s\n' "$EMAIL" | ssh -i "$tmp/key" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
  "ubuntu@$host" "set -e
  read -r email
  printf '%s\n' \"\$email\" | sudo tee /etc/oauth2-proxy/allowed-emails.txt >/dev/null
  sudo chown root:oauth2-proxy /etc/oauth2-proxy/allowed-emails.txt
  sudo chmod 640 /etc/oauth2-proxy/allowed-emails.txt
  sudo sed -i '/^SEC_USER_AGENT=/d' /opt/daytrader/.env
  printf 'SEC_USER_AGENT=%s %s\n' $(printf '%q' "$NAME") \"\$email\" | sudo tee -a /opt/daytrader/.env >/dev/null
  sudo systemctl restart daytrader
  sudo systemctl enable --now oauth2-proxy >/dev/null 2>&1
  sudo systemctl restart oauth2-proxy
  echo \"Done. Open https://blackumber.com and sign in with \$email.\""
