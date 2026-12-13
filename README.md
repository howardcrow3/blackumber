# blackumber.com

Hosting for the DayTrader dashboard at https://blackumber.com, behind Google sign-in.

```
browser --HTTPS--> nginx (443) --> oauth2-proxy (127.0.0.1:4180, Google login)
                                     --> DayTrader dashboard (127.0.0.1:8050, systemd)
```

Runs on the `howardcrow-ec2-ubuntu` server next to the other sites, which this setup leaves alone.

## Files

- `deploy/install.sh`: install or update everything on the server (`sudo bash install.sh`).
- `deploy/push-secrets.sh`: from the Mac, copy `~/daytrader/.env` and the Google OAuth client to the server over SSH.
- `deploy/systemd/`: services that restart on their own.
- `deploy/nginx/blackumber.com.conf`: the nginx site; certbot adds HTTPS.
- `deploy/oauth2-proxy.cfg`: Google login settings, only addresses in `/etc/oauth2-proxy/allowed-emails.txt` get in.
  Visitors who aren't signed in see the landing page from the DayTrader repo (`dashboard/welcome.html`),
  which `install.sh` copies to `/etc/oauth2-proxy/templates/sign_in.html`.

## Secrets

None in this repo. They live only on the server: `/opt/daytrader/.env` (mode 600) and
`/etc/oauth2-proxy/secrets.env` (mode 640, oauth2-proxy group).

## Update the dashboard

Re-run `sudo bash deploy/install.sh` on the server: it pulls the DayTrader branch and restarts.
