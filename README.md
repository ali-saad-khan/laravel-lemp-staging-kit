# laravel-lemp-staging-kit

Scripts and configs to put a **Laravel** app (optionally with a built **Angular/React admin** served from `public/`) on a small **Ubuntu 24.04 VPS** with **nginx, PHP-FPM and MySQL**. No Docker, no Redis, no CI: five small bash scripts you can read in five minutes.

Extracted from a real staging deployment of a private Laravel + Angular platform on a 4 GB VPS. Write-up with the reasoning behind each step: **[Deploying a Laravel + Angular App to a 4 GB VPS](https://saadconsulting.tech/blog/deploy-laravel-angular-vps-lemp-runbook)**.

## What it does

| Script | Run as | Does |
|---|---|---|
| `scripts/01-provision.sh` | root, once | nginx, PHP-FPM, MySQL, Composer, certbot; `deploy` user; DB + dedicated DB user; dedicated FPM pool; nginx site; scheduler cron; ufw (22/80/443); 2 GB swap |
| `scripts/local-sync.sh` | your machine | optional local build, then rsync of the app (never touches the server's `.env`, `storage/`, `vendor/`) |
| `scripts/02-deploy-app.sh` | `deploy` | `composer install --no-dev`, writes `.env`, permissions, `storage:link`, `view:cache` |
| `scripts/03-load-data.sh` | root | imports a dump, skips rows of huge tables, runs your anonymise SQL, migrates, restores uploads |
| `scripts/04-tls.sh` | root | Let's Encrypt via certbot (works with `<ip>.sslip.io` names too) |
| `scripts/99-smoke.sh` | anywhere | checks a list of URLs and an optional login |

## Quick start

```bash
# 1. on the VPS, as root
DOMAIN=203-0-113-7.sslip.io SPA_PATH=/backend ./scripts/01-provision.sh   # SPA_PATH is optional

# 2. from your machine
APP_SRC=~/code/my-app VPS=deploy@203.0.113.7 BUILD_CMD="pnpm build" EXTRA_EXCLUDES="public/uploads" ./scripts/local-sync.sh

# 3. on the VPS, as deploy
sudo -u deploy ENV_FILE=examples/env-overrides.example.env bash scripts/02-deploy-app.sh

# 4. data (optional), as root
./scripts/03-load-data.sh --dump /root/dump.sql --skip-tables big_log_table --anonymize examples/anonymize.example.sql

# 5. HTTPS and checks
EMAIL=you@example.com ./scripts/04-tls.sh
BASE=https://203-0-113-7.sslip.io PATHS="/ /backend/" ./scripts/99-smoke.sh
```

Variables (all optional): `APP_USER`, `REPO_DIR`, `APP_SUBDIR`, `DB_NAME`, `DB_USER`, `PHP_VER`, `SCHEME`, `SPA_PATH`, `INSTALL_NODE`.

## Why it is built this way (the traps it handles)

1. **No `config:cache` / `optimize`.** If any code calls `env()` outside `config/`, it returns `null` once config is cached. Views only.
2. **Empty is not unset.** `KEY=` in `.env` is an empty string and skips config defaults. Comment keys out, do not blank them.
3. **FPM `chdir`.** Code that writes to `./uploads` needs the pool's working directory set to `public/`.
4. **Missing git-ignored folders.** `storage/framework/{cache,sessions,views}` do not exist on a fresh server: the scripts create them with group ownership and the setgid bit; the cron runs as `www-data` so CLI and web files stay writable to both.
5. **nginx `fastcgi-php.conf` already has `try_files`**; repeating it fails `nginx -t`.
6. **Dump import.** `mysqldump` writes a table's rows across many lines, so skipping `INSERT INTO` lines corrupts the import. The kit drops everything between `DISABLE KEYS` and `ENABLE KEYS` of the chosen tables.
7. **Staging holds no real customer data.** Anonymise right after the import, keep integration keys empty or sandbox, use the `log` mailer.

## What was tested, and what was not

The scripts were rehearsed end to end in a fresh `ubuntu:24.04` container (provision, deploy, dump import with skipped table, uploads, smoke test) before being used on a server. That caught several bugs in the scripts themselves (for example the FPM config check failing before the app folder existed, and a duplicated `try_files`). **Not testable in a container, so verify on the real server:** ufw, swap, systemd units, certbot and DNS, and the SSH/rsync hop from your machine.

## Not included (on purpose)

Backups, monitoring, Redis/queue workers, zero-downtime releases. Add what your project needs; this is a staging kit.

## License

MIT
