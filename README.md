# Rhino LAMP

A modern, security-minded LAMP stack for Docker, maintained by **RhinoPCTec**.
Based on [sprintcube/docker-compose-lamp](https://github.com/sprintcube/docker-compose-lamp), rebuilt for 2026 with current versions, a Python/FastAPI service, and safer defaults for real servers.

| Service | Version | Notes |
|---|---|---|
| Apache + PHP | **PHP 8.5** on Debian 13 (trixie) | OPcache + JIT, 26 extensions, Composer |
| MySQL | **8.4 LTS** | Bound to 127.0.0.1, utf8mb4, slow-query log |
| Redis | **8.10** | Password required, AOF persistence, LRU eviction |
| PostgreSQL | **18** | Optional (profile `postgres`) |
| Python | **3.14** + FastAPI 0.168 | Optional (profile `python`), served at `/api/` |
| phpMyAdmin | 5.2 | Always on, auto-logged in as root, localhost only unless you change `PMA_BIND` |

## Installation

New to Docker or Linux? Follow the step-by-step **[install guide](INSTALL.md)** instead. It covers server prep, Docker, the Cloudflare Tunnel, backups and common errors.

```shell
git clone https://github.com/rhinopctec/rhino-lamp.git
cd rhino-lamp/
cp sample.env .env
// modify .env as needed: at minimum, replace every CHANGE_ME password
docker compose up -d
// visit localhost:8081
```

The first `docker compose up -d` builds the PHP and Python images, which takes 3 to 6 minutes. Later starts take seconds. Run `docker compose ps` and wait until every service shows `(healthy)`. phpMyAdmin has no health check, so it just shows `Up`.

Your LAMP stack is now ready! Open `http://localhost:8081` (or `http://<server-ip>:8081`). From your own network you'll see the status page with versions, extensions and connections. Visitors from the internet only see "Rhino LAMP is running." Replace `www/` with your site.

**Shortcut for passwords:** instead of `cp sample.env .env` and editing by hand, run `sh scripts/init-env.sh`. It creates `.env` with strong random passwords. Save a copy of `.env` in your password manager.

## What changed from sprintcube

| Area | sprintcube | Rhino LAMP |
|---|---|---|
| PHP | 5.4 to 8.4, one Dockerfile per version | 8.5 default, any version via `PHP_VERSION` |
| Extensions | Hand-compiled, pinned PECL versions | [`install-php-extensions`](https://github.com/mlocati/docker-php-extension-installer), always matched to the PHP version |
| Database | MySQL 8.0 with old native auth forced on | MySQL 8.4 LTS, modern auth (legacy switch documented) |
| Passwords | `tiger` / `docker` | `CHANGE_ME` placeholders, or random 32-character passwords via `init-env.sh` |
| Ports | MySQL, Redis, phpMyAdmin open on all interfaces | Databases on 127.0.0.1 only, phpMyAdmin too by default |
| phpMyAdmin | Always on, auto-logged in as root | Always on, auto-logged in as root, but reachable only from the server itself by default |
| Xdebug | Always installed | Off; enable with `INSTALL_XDEBUG=true` |
| PHP config | Development | Production base + tuned overrides, errors logged not displayed |
| Apache | Defaults | Version hidden, dotfiles and backups blocked, security headers, Cloudflare real IP |
| Health | None | Healthchecks on every service, startup ordering |
| Python | None | FastAPI service at `/api/`, current packages, zero known vulnerabilities at release |
| Backups | None | `scripts/backup.sh` (MySQL, PostgreSQL, www, .env) |

## PHP extensions

Installed: apcu, bcmath, calendar, exif, gd, gettext, gmp, igbinary, imagick, intl, ldap, mysqli, opcache, pcntl, pdo_mysql, pdo_pgsql, pgsql, redis, soap, sockets, uuid, xsl, zip, plus Composer.
Built into the official image: ctype, curl, dom, fileinfo, mbstring, openssl, pdo_sqlite, sodium, sqlite3, xml and others.

Need another? Add it to the `install-php-extensions` list in `bin/php/Dockerfile` and run `docker compose up -d --build web`. Supported names: [full list](https://github.com/mlocati/docker-php-extension-installer#supported-php-extensions).

## Python packages

`bin/python/requirements.in` lists what you ask for; `requirements.txt` is the fully pinned, tested set (41 packages).

Core: fastapi, uvicorn[standard], sqlalchemy, pydantic, bcrypt, cryptography, httpx, psycopg[binary].
Added: python-multipart, pydantic-settings, email-validator, pymysql, redis, alembic, pyjwt, jinja2, python-dotenv.

To update later:

```bash
pip install uv
uv pip compile --python-version 3.14 bin/python/requirements.in -o bin/python/requirements.txt --upgrade
pip install pip-audit && pip-audit -r bin/python/requirements.txt
docker compose up -d --build app
```

The sample app (`app/main.py`) exposes `/api/health` and `/api/status`, which checks MySQL, PostgreSQL and Redis. Interactive docs at `/api/docs` appear when `APP_ENV=development`.

## Optional services

Set `COMPOSE_PROFILES` in `.env` (comma separated), then `docker compose up -d`:

- `python`: FastAPI app at `/api/`
- `postgres`: PostgreSQL 18

## phpMyAdmin

phpMyAdmin is always on at `http://127.0.0.1:8801` on the server and signs in as the MySQL root user automatically. From your PC, open an SSH tunnel with `ssh -L 8801:127.0.0.1:8801 root@<server>`, then go to `http://localhost:8801`.

To open it from any PC on your network without a tunnel, set `PMA_BIND=0.0.0.0` in `.env`, run `docker compose up -d`, then go to `http://<server-ip>:8801`. Only do this on a network where you trust every device, and never on an internet-facing server. Ports opened by Docker bypass `ufw`, so don't rely on it to block this one.

> **There is no login page.** Anyone who can reach phpMyAdmin, including other containers in this stack, has full control of every MySQL database. Never forward its port on your router or publish it through a Cloudflare Tunnel or proxy. To turn it off, run `docker compose stop phpmyadmin`; the next `docker compose up -d` starts it again. To require a login, remove `PMA_USER` and `PMA_PASSWORD` from `docker-compose.yml`.
>
> **phpMyAdmin 5.2.3 has unpatched CVEs** (CVE-2026-119427 SQL injection in Designer, CVE-2026-119561 WebAuthn 2FA bypass), another reason to keep it off the internet.

## Connecting from code

Inside the stack, use the service names as hostnames:

| From | MySQL | PostgreSQL | Redis |
|---|---|---|---|
| PHP | `mysql:3306` | `postgres:5432` | `redis:6379` + password |
| Python | `MYSQL_URL` env | `POSTGRES_URL` env | `REDIS_URL` env |
| Host machine | `127.0.0.1:3601` | `127.0.0.1:5431` | `127.0.0.1:6371` |

Credentials are passed to PHP as environment variables (`getenv('MYSQL_PASSWORD')`), so nothing sensitive needs to live in `www/`.

## Migrating an existing sprintcube site

1. Dump the old database: `docker compose exec database mysqldump -uroot -p --all-databases --single-transaction > old.sql`
2. Copy your site into `www/` and `old.sql` into `config/initdb/mysql/`.
3. Start Rhino LAMP with an empty `data/` folder. The dump imports automatically on first start.
4. If the old app can't log in with an "authentication plugin" error, uncomment `mysql_native_password = ON` in `config/mysql/rhino.cnf` and restart MySQL.
5. If the site hardcodes `database` as the MySQL host, change it to `mysql` (or read `getenv('MYSQL_HOST')`).

## HTTPS

- **Cloudflare Tunnel (recommended):** run `cloudflared` on the server and point a public hostname at `http://127.0.0.1:8081`. Set `HTTP_BIND=127.0.0.1` so the site is only reachable through the tunnel. Real visitor IPs are logged automatically.
  - If `cloudflared` runs on a different machine, add that machine's IP to `TRUSTED_PROXIES` in `.env` (space separated), then `docker compose up -d web`.
  - Only Cloudflare's edge and `TRUSTED_PROXIES` may set the visitor IP. Anyone else's `CF-Connecting-IP` header is ignored, so visitors can't fake an IP or a private address to see the status page.
- **Cloudflare proxy (orange cloud, no tunnel):** works as is. Cloudflare's IP ranges are in `bin/php/apache/cloudflare-ips.txt`; refresh them from [cloudflare.com/ips](https://www.cloudflare.com/ips/) now and then and rebuild with `docker compose up -d --build web`.
- **Certificates on the server:** put `cert.pem` and `cert-key.pem` in `config/ssl/` and uncomment the `*:443` block in `config/apache/sites/000-default.conf`. The site then answers at `https://<server-ip>:4443`.

## Backups

```bash
sh scripts/backup.sh            # writes backups/<timestamp>/, keeps 14 days
crontab -e                     # nightly at 2:15 AM:
15 2 * * * sh /root/docker/rhino-lamp/scripts/backup.sh >> /var/log/rhino-lamp-backup.log 2>&1
```

Each backup includes a copy of `.env`, so store the `backups/` folder securely (for example in your Veeam job).

## Common commands

| Task | Command |
|---|---|
| Status | `docker compose ps` |
| Logs | `docker compose logs -f web` (or mysql, app, redis) |
| Restart after config change | `docker compose restart web` |
| Rebuild after Dockerfile change | `docker compose up -d --build` |
| PHP shell / Composer | `docker compose exec web bash` |
| MySQL console | `docker compose exec mysql mysql -uroot -p` |
| Update base images | `docker compose pull && docker compose up -d --build` |
| Stop (keep data) | `docker compose down` |

## Layout

```
bin/php/            PHP 8.5 + Apache image (extensions, hardening)
bin/python/         Python 3.14 image and pinned requirements
app/                FastAPI application (mounted read-only)
www/                Website document root
config/apache/      Virtual hosts (proxy /api/ to the Python app)
config/php/         php.ini overrides
config/mysql/       MySQL tuning
config/initdb/      SQL run on first database start
config/ssl/         Certificates (not committed)
scripts/            init-env.sh, backup.sh
data/  logs/  backups/   Runtime data (not committed)
```

## License

MIT. Original work copyright Narendra Vaghela and Malte Graebner; modifications copyright RhinoPCTec.
