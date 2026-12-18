# Rhino LAMP

A LAMP stack for Docker, maintained by **RhinoPCTec**: Apache, PHP, MySQL, Redis, PostgreSQL, a Python API and phpMyAdmin, set up with one command.

Based on [sprintcube/docker-compose-lamp](https://github.com/sprintcube/docker-compose-lamp), rebuilt with current versions and safer defaults.

## Install

You need Ubuntu 24.04 or Debian 13, root access, and [Docker](https://docs.docker.com/engine/install/) with Compose 2.24 or newer.

```bash
git clone https://github.com/rhinopctec/rhino-lamp.git
cd rhino-lamp
./rhino install
```

That creates your settings with random passwords, builds everything, waits until every service is healthy and prints the addresses to open. New to Linux or Docker? Follow the [step-by-step guide](INSTALL.md).

To choose your own settings, add them to the command. Any name in [sample.env](sample.env) works:

```bash
./rhino install HTTP_PORT=8090 MYSQL_PASSWORD=my-password
```

## The `rhino` command

| Command | What it does |
|---|---|
| `./rhino status` | Shows what's running and the addresses to open |
| `./rhino doctor` | Finds out what's wrong and says how to fix it |
| `./rhino set NAME=value` | Changes settings, including passwords, and applies them |
| `./rhino logs web` | Follows a log (`web`, `mysql`, `redis`, `postgres`, `app`, `phpmyadmin`) |
| `./rhino start`, `stop`, `restart` | What they say |
| `./rhino site add DOMAIN` | Adds another website ([more](#several-websites)) |
| `./rhino backup` | Backs up databases, websites and settings now |
| `./rhino backup-nightly` | Does that every night at 2:15 AM |
| `./rhino restore FOLDER` | Puts a backup back |
| `./rhino update` | Backs up, then gets the newest version |
| `./rhino wipe` | Deletes all databases and starts over (asks first) |

## What you get

| Service | Version | Port on the server | Who can connect |
|---|---|---|---|
| Website (Apache + PHP) | PHP 8.5 | 8081 | Your network |
| HTTPS | | 4443 | Your network, once you add a certificate |
| phpMyAdmin | 5.2 | 8801 | This server only (`PMA_BIND`) |
| MySQL | 8.4 LTS | 3601 | This server only |
| PostgreSQL (optional) | 18 | 5431 | This server only |
| Redis | 8.10 | 6371 | This server only |
| Python API (optional) | 3.14 + FastAPI | | Through the website, at `/api/` |

**Where things live**

| What | Where |
|---|---|
| Your website | `www/` in this folder. Git ignores it, so updates never touch it |
| Other websites | `sites/DOMAIN/`. Git ignores them too |
| Databases | Docker volumes, outside this folder |
| Backups | `/var/backups/rhino-lamp/<name>/` (`BACKUP_DIR`) |
| Settings and passwords | `.env` in this folder. Keep a copy in your password manager |

## Connecting from your code

Inside the stack, use the service names and the standard ports, not the ports above:

| From | MySQL | PostgreSQL | Redis |
|---|---|---|---|
| PHP | `mysql:3306` | `postgres:5432` | `redis:6379` + password |
| Python | `MYSQL_URL` | `POSTGRES_URL` | `REDIS_URL` |

PHP gets the logins as environment variables: `getenv('MYSQL_DATABASE')`, `getenv('MYSQL_USER')`, `getenv('MYSQL_PASSWORD')`, and the same with `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD` and `REDIS_PASSWORD`. Nothing secret needs to be in `www/`.

## Several websites

```bash
./rhino site add shop.example.com
./rhino site add example.org www.example.org
```

Each website gets its own folder (`sites/shop.example.com/`), its own MySQL database and login, and its own sessions. They all share the same port, and Apache picks the right one by its domain name. The same `getenv('MYSQL_DATABASE')`, `getenv('MYSQL_USER')` and `getenv('MYSQL_PASSWORD')` return the right login in each one. The main website stays in `www/`.

| Command | What it does |
|---|---|
| `./rhino site list` | Shows every website, its folder and its database |
| `./rhino site remove DOMAIN` | Removes a website, after backing it up (asks first) |
| `./rhino site restore DOMAIN FOLDER` | Puts one website back from any backup, without touching the others |

**Point each domain at the server**

- **Public:** in your Cloudflare Tunnel, add a public hostname for each domain. They all use type `HTTP` and URL `127.0.0.1:8081`. Cloudflare takes care of HTTPS.
- **Your network only:** add each name to your DNS with the server's IP, then open `http://shop.example.com:8081`.

**Good to know**

- The main website answers to every name that no other website uses. To show "404 Not Found" for unknown names instead, name its own domains: `./rhino set "MAIN_DOMAINS=example.com www.example.com"`.
- PHP can read a website's files but not change them. If a website needs to save uploads, give it that one folder: `chown -R 33:33 sites/DOMAIN/uploads`.
- To serve a subfolder such as `public/` (Laravel, Symfony), change `DocumentRoot` in `config/apache/sites/site-DOMAIN.conf`, then run `./rhino restart`.
- PostgreSQL, Redis, APCu and the Python API are shared. Give each website its own key prefix in Redis and APCu.

> **Only host websites you trust together.** They share one Apache and PHP, so someone who breaks into one can read the others' files and probably their passwords. Websites of different customers belong in separate installs.

## phpMyAdmin

> **phpMyAdmin signs in as root with no password.** Anyone who can open it controls every MySQL database, and so does a hacked website in this stack. Never forward its port on your router or publish it through a tunnel. phpMyAdmin 5.2.3 also has unpatched CVEs (CVE-2026-119427, CVE-2026-119561).

By default only the server itself can open it. From your PC, use an SSH tunnel and then go to `http://localhost:8801`:

```bash
ssh -L 8801:127.0.0.1:8801 root@SERVER-IP
```

On a network where you trust every device, you can open it without a tunnel. `ufw` does not block ports opened by Docker, so don't rely on it here:

```bash
./rhino set PMA_BIND=0.0.0.0
```

To ask for a login instead, delete the `PMA_USER` and `PMA_PASSWORD` lines in `docker-compose.yml` and run `./rhino restart`.

## Putting it on the internet

- **Cloudflare Tunnel (recommended):** run `./rhino set HTTP_BIND=127.0.0.1`, run `cloudflared` on the server, and point your hostname at `http://127.0.0.1:8081`. If `cloudflared` runs on another machine, add its IP to `TRUSTED_PROXIES` too.
- **Your own certificate:** put `cert.pem` and `cert-key.pem` in `config/ssl/`, uncomment the `*:443` block in `config/apache/sites/000-default.conf`, then run `./rhino restart`.

Use strong passwords first. Only Cloudflare and `TRUSTED_PROXIES` can report a visitor's real IP, so visitors can't fake one. Cloudflare's ranges are in `bin/php/apache/cloudflare-ips.txt`.

## Customizing

| To change | Edit | Then run |
|---|---|---|
| PHP limits | `config/php/php.ini` | `./rhino restart` |
| MySQL tuning | `config/mysql/rhino.cnf` | `./rhino restart` |
| One website's Apache settings | `config/apache/sites/site-DOMAIN.conf` | `./rhino restart` |
| PHP extensions | The list in `bin/php/Dockerfile` ([names](https://github.com/mlocati/docker-php-extension-installer#supported-php-extensions)) | `./rhino install` |
| Python packages | `bin/python/requirements.in`, then regenerate `requirements.txt` with `uv pip compile --python-version 3.14 bin/python/requirements.in -o bin/python/requirements.txt` | `./rhino install` |
| Python app | `app/` | `./rhino restart` |

PHP comes with apcu, bcmath, calendar, exif, gd, gettext, gmp, igbinary, imagick, intl, ldap, mysqli, opcache, pcntl, pdo_mysql, pdo_pgsql, pgsql, redis, soap, sockets, uuid, xsl, zip and Composer.

## Updating

```bash
./rhino update
```

If your copy came from a zip file, it can't update itself. Back up, download the new version into a new folder, copy your `.env`, `www`, `sites` and any `config/apache/sites/site-*.conf` files into it, and run `./rhino install` there. Your databases are in Docker, so the new folder picks them up.

## Upgrading from version 1

Version 1 kept its databases in a `data` folder and had no `rhino` command. **Don't delete its folder while it's running.** In the old folder:

```bash
docker compose exec -T mysql sh -c 'exec mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --databases "$MYSQL_DATABASE"' > /root/old-mysql.sql
docker compose exec -T postgres sh -c 'exec pg_dump --no-owner -U "$POSTGRES_USER" "$POSTGRES_DB"' > /root/old-postgres.sql
ls -lh /root/old-*.sql
docker compose down
```

Check that both files are bigger than 0 before the last command. Then rename the old folder, install the new version, and copy your site from the old `www` into the new one. Before `./rhino install`, put the dumps in `config/initdb/mysql/` and `config/initdb/postgres/`, and they load by themselves.

Moving from sprintcube works the same way. Its PHP code probably uses `database` as the MySQL host: change that to `mysql`.

## Lessons learned

Version 1 broke on a real server. Each failure is now designed out, and [tests/smoke.sh](tests/smoke.sh) replays them in a real install.

| What went wrong | What's different now |
|---|---|
| Deleting the project folder deleted the databases, and the backups with them | Databases are in Docker volumes and backups in `/var/backups` |
| The folder was replaced while running, and the website became "403 Forbidden" | A missing folder is an error instead of a silent empty site, and `./rhino doctor` spots a replaced one |
| A password with a `$` in it was silently cut short | `rhino` refuses characters that Docker would change |
| Changing a password in `.env` locked you out of the database | `./rhino set` changes it in both places |
| A re-created `.env` no longer matched the existing databases | `./rhino install` notices and stops before changing anything |
| The backup reported success even when the database dump had failed | Every dump is checked, and a failed backup leaves nothing behind |
| A setting was changed but never took effect | `./rhino set` applies it, and `./rhino doctor` compares the two |
| Setup took a dozen pasted commands that depended on the right folder and container names | One command, which works from any folder |
| An update could leave new files unreadable for the services that need them | The private file mode of a backup stays inside the backup, and an update repairs old installs |
| Changes were published without being tested | Every push is installed and tested on GitHub |

## License

MIT. Original work copyright Narendra Vaghela and Malte Graebner; modifications copyright RhinoPCTec.
