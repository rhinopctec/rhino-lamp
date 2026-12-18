# Rhino LAMP install guide

From a bare Linux server to a running website in 13 steps, about 30 minutes. No Docker or Linux experience needed.

For each step: copy the command, paste it into your server, and check you see what **You should see** describes before moving on. Wherever a command says `SERVER-IP`, put your server's IP address instead (for example `192.168.1.50`).

**Contents:** [Before you start](#before-you-start) · [Prepare the server](#prepare-the-server-steps-14) · [Install Rhino LAMP](#install-rhino-lamp-steps-59) · [Go live](#put-your-site-online-and-keep-it-safe-steps-1013) · [Problems](#something-went-wrong) · [Everyday commands](#everyday-commands)

```
Visitors ──► Cloudflare ──tunnel──► Your Linux server
                                     └─ Docker · Rhino LAMP
                                         ├─ Apache + PHP 8.5   (your site, port 8081)
                                         ├─ MySQL 8.4 LTS
                                         ├─ Redis
                                         ├─ PostgreSQL          (optional)
                                         ├─ Python API at /api/ (optional)
                                         └─ phpMyAdmin          (server-only by default, no login)
                                     Databases never face the internet.
```

## Before you start

| You need | Details |
|---|---|
| A Linux server | Ubuntu 24.04 LTS or Debian 13; a fresh install is best. A VPS, a VM or a spare PC all work. |
| 2 GB RAM, 20 GB disk | 4 GB RAM is more comfortable with PostgreSQL and the Python API turned on. |
| The root password or SSH key | You log in as root. Every command here assumes that. |
| A password manager | Step 6 creates database passwords you must save. |

---

## Prepare the server (steps 1–4)

### Step 1 – Check your server is Ubuntu or Debian

Log in at the server's own screen or your host's web console and run:

```bash
cat /etc/os-release
```

✅ **You should see:** a line like `PRETTY_NAME="Ubuntu 24.04 LTS"` or `"Debian GNU/Linux 13 (trixie)"`.

⚠️ **Watch out:** anything else (CentOS, Windows Server…)? Stop here: this guide won't work as written.

### Step 2 – Connect to the server from your PC

On Windows open **PowerShell** (Start menu → type PowerShell). On a Mac open **Terminal**. Then:

```bash
ssh root@SERVER-IP
```

The first time, it asks *"Are you sure you want to continue connecting?"* Type `yes` and press Enter, then enter the root password. Nothing shows while you type the password; that's normal.

✅ **You should see:** the prompt changes to something like `root@myserver:~#`. Every command from here on runs in this window.

### Step 3 – Install Docker

Docker runs every part of Rhino LAMP in its own sealed box. This uses Docker's official installer and takes 1 to 3 minutes.

```bash
curl -fsSL https://get.docker.com | sh
docker compose version
```

✅ **You should see:** `Docker Compose version v2…` (or newer).

### Step 4 – Install Git and OpenSSL

Git downloads Rhino LAMP. OpenSSL makes the random passwords in step 6.

```bash
apt update && apt install -y git openssl
```

✅ **You should see:** it finishes with no lines starting with `E:`.

---

## Install Rhino LAMP (steps 5–9)

### Step 5 – Download Rhino LAMP

```bash
mkdir -p /root/docker && cd /root/docker
git clone https://github.com/rhinopctec/rhino-lamp.git
cd rhino-lamp
```

✅ **You should see:** the prompt ends in `rhino-lamp#`. Run `ls` and you'll see `docker-compose.yml`, `www` and `scripts`.

### Step 6 – Create your passwords

This writes your settings file, `.env`, with strong random passwords for every database.

```bash
sh scripts/init-env.sh
cat .env
```

✅ **You should see:** `Created .env with random passwords`. The second command shows the file: **copy the whole thing into your password manager now.**

⚠️ **Watch out:** run `init-env.sh` only once. If it says `.env already exists`, you already did this step; carry on.

### Step 7 – Choose your options (you can skip this)

The defaults work. Open the settings only to change the time zone, the web port or which extras run.

```bash
nano .env
```

Move with the arrow keys. To save: **Ctrl+O**, **Enter**, then **Ctrl+X** to exit.

| Setting | What it does |
|---|---|
| `TZ` | Your time zone, e.g. `America/New_York`. Default `America/Chicago`. |
| `COMPOSE_PROFILES` | Extras to start. Default `python,postgres`. Leave it empty for just the website + MySQL + Redis + phpMyAdmin. |
| `HTTP_PORT` | The port your website answers on. Default 8081; change it only if something else already uses it. |
| `PMA_BIND` | Who can open phpMyAdmin. Default `127.0.0.1`: only the server or an SSH tunnel. `0.0.0.0`: anyone on your network, with no password, so use it only on a network you trust and never on an internet-facing server. |

⚠️ **Watch out:** don't change any password after step 8. The databases remember the first ones.

### Step 8 – Start everything

The first start builds PHP and Python: expect 3 to 6 minutes of scrolling text. Later starts take seconds.

```bash
docker compose up -d
```

✅ **You should see:** lines saying `Started` or `Healthy` for each part.

### Step 9 – Check every part is healthy

Give it a minute after step 8, then:

```bash
docker compose ps
```

✅ **You should see:** every line shows `(healthy)` in the STATUS column, except phpMyAdmin, which has no health check and just shows `Up`.

⚠️ **Watch out:** `(health: starting)`? Wait 30 seconds and run it again. `(unhealthy)` or `Exited`? See [Something went wrong](#something-went-wrong).

---

## Put your site online and keep it safe (steps 10–13)

### Step 10 – Open it in your browser

On a PC on the same network as the server, go to `http://SERVER-IP:8081`.

✅ **You should see:** a status page listing versions and green connections. Visitors from the internet only see *"Rhino LAMP is running."* That's on purpose.

### Step 11 – Add your website

Your site lives in the `www` folder. Replace the sample page with your files. Run this in PowerShell **on your PC** (not the server), from the folder that holds your site:

```powershell
scp -r .\* root@SERVER-IP:/root/docker/rhino-lamp/www/
```

Prefer dragging files? Use [WinSCP](https://winscp.net/): connect to the server as root and drop your files into `/root/docker/rhino-lamp/www`.

✅ **You should see:** refresh the browser and your site appears. No restart needed.

⚠️ **Watch out:** if your site needs a database, use host `mysql` in your PHP code, and read the name, user and password with `getenv('MYSQL_DATABASE')`, `getenv('MYSQL_USER')` and `getenv('MYSQL_PASSWORD')`.

### Step 12 – Go public safely with a Cloudflare Tunnel

A tunnel puts your site on the internet without opening any ports on your router or firewall. First make the site reachable only through the tunnel. Back on the server:

```bash
cd /root/docker/rhino-lamp && sed -i 's/^HTTP_BIND=.*/HTTP_BIND=127.0.0.1/' .env
docker compose up -d
```

Then in the Cloudflare dashboard:

1. **Zero Trust → Networks → Tunnels → Create a tunnel → Cloudflared.**
2. Copy the install command Cloudflare shows for Debian/Ubuntu and run it on the server.
3. Under **Public hostname**, pick your domain, set **Service** to `HTTP` and **URL** to `127.0.0.1:8081`.

✅ **You should see:** your domain opens your site from anywhere, and the server's IP no longer answers from outside.

⚠️ **Watch out:** set the URL to `127.0.0.1:8081`, **not** the server's IP. With the server IP, every visitor would see the full status page.

### Step 13 – Turn on nightly backups

This backs up all databases, the `www` folder and your settings every night at 2:15 AM and keeps 14 days. First test it once:

```bash
sh scripts/backup.sh
crontab -e
```

`crontab` may ask you to pick an editor: type `1` (nano) and press Enter. Go to the bottom, paste this line, then **Ctrl+O**, **Enter**, **Ctrl+X**:

```
15 2 * * * sh /root/docker/rhino-lamp/scripts/backup.sh >> /var/log/rhino-lamp-backup.log 2>&1
```

✅ **You should see:** the test prints `Finished. Kept the last 14 days.` and a new folder appears in `backups/`.

⚠️ **Watch out:** backups include your `.env` with every password. Copy the `backups` folder off the server (for example in your Veeam job) and keep it private.

---

## Something went wrong?

| Error | Fix |
|---|---|
| `docker: command not found` | Step 3 didn't finish. Run it again: `curl -fsSL https://get.docker.com \| sh` |
| `permission denied … docker.sock` | You're not logged in as root. Run `sudo -i`, then `cd /root/docker/rhino-lamp` and try again. |
| `port is already allocated` / `address already in use` | Another app uses one of the ports. The error shows which. Change the matching `_PORT` line in `.env` (for example `HTTP_PORT=8082`) and run `docker compose up -d`. |
| A service shows `(unhealthy)` or `Exited` | Read its log, e.g. `docker compose logs mysql` (or `web`, `redis`, `app`). The last lines say what's wrong. |
| MySQL says `Access denied` after you edited `.env` | Passwords were changed after the first start. On a brand-new install with no data you care about: `docker compose down`, `rm -rf data/mysql/*`, `docker compose up -d`. **This deletes the database.** |
| `.env already exists` | You ran step 6 before. Skip it and keep the passwords you saved. |
| Scripts fail with `not found` or `$'\r'` | The files were edited on Windows. Fix them with `sed -i 's/\r$//' scripts/*.sh` |
| Internet visitors see the full status page | Your tunnel points at the server's IP. Change its URL to `127.0.0.1:8081` (step 12). |
| The browser can't reach `http://SERVER-IP:8081` | Check step 9 first. Then allow port 8081 in the server's firewall: `ufw allow 8081/tcp`. After step 12 this is expected from outside. |

## Everyday commands

Run these from the Rhino LAMP folder. If you've logged out and back in, first run `cd /root/docker/rhino-lamp`.

| To do this | Run |
|---|---|
| See what's running | `docker compose ps` |
| Read the web server log | `docker compose logs -f web` |
| Restart after changing a config file | `docker compose restart web` |
| Apply changes to `.env` | `docker compose up -d` |
| Get updates to Rhino LAMP | `git pull && docker compose up -d --build` |
| Update to the newest base images | `docker compose pull && docker compose up -d --build` |
| Open a MySQL console | `docker compose exec mysql mysql -uroot -p` |
| Use phpMyAdmin (from your PC) | `ssh -L 8801:127.0.0.1:8801 root@SERVER-IP`, then open `http://localhost:8801`. It signs in as root by itself. With `PMA_BIND=0.0.0.0`, skip the tunnel and open `http://SERVER-IP:8801`. |
| Stop everything (data is kept) | `docker compose down` |

For everything else (extensions, Python packages, HTTPS certificates, migrating from sprintcube) see the [README](README.md).
