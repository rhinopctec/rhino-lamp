# Rhino LAMP install guide

From a bare Linux server to a running website. No Docker or Linux experience needed. Wherever you see `SERVER-IP`, use your server's IP address, for example `192.168.1.50`.

You need a server with Ubuntu 24.04 or Debian 13, its root login, about 2 GB of memory and 20 GB of disk, and a password manager.

## 1. Connect to the server

On Windows open **PowerShell**, on a Mac open **Terminal**:

```bash
ssh root@SERVER-IP
```

Type `yes` if it asks about the fingerprint, then the password. Nothing shows while you type it. Everything below runs in this window.

## 2. Install Docker and Git

```bash
curl -fsSL https://get.docker.com | sh
apt install -y git
docker compose version
```

✅ The last line should say version 2.24 or higher.

## 3. Install Rhino LAMP

```bash
mkdir -p /root/docker && cd /root/docker
git clone https://github.com/rhinopctec/rhino-lamp.git
cd rhino-lamp
./rhino install
```

The first time takes 3 to 6 minutes.

✅ It ends with `Rhino LAMP is running` and the addresses to open.

⚠️ If it ends with `STOPPED`, nothing is half-finished: the message says what to do. Fix that, then run the same command again.

## 4. Save your passwords

```bash
cat .env
```

Copy all of it into your password manager.

## 5. Open your website

Go to `http://SERVER-IP:8081` in your browser.

✅ You should see a status page with every service marked **Connected**.

## 6. Add your own site

Your site lives in the `www` folder. On **your PC**, open PowerShell in the folder that holds your site and run:

```powershell
scp -r .\* root@SERVER-IP:/root/docker/rhino-lamp/www/
```

Or use [WinSCP](https://winscp.net/) and drag the files there. Then, on the server:

```bash
chmod -R a+rX /root/docker/rhino-lamp/www
```

For a database, use the host `mysql` in your PHP code, with `getenv('MYSQL_DATABASE')`, `getenv('MYSQL_USER')` and `getenv('MYSQL_PASSWORD')`.

## 7. Turn on nightly backups

```bash
cd /root/docker/rhino-lamp
./rhino backup
./rhino backup-nightly
```

✅ The first command ends with `Finished` and the folder it saved to. Copy that folder to another machine regularly, and keep it private, because it contains your passwords.

## 8. Put it on the internet (optional)

Use a Cloudflare Tunnel, so you don't open any ports on your router. First make the site reachable only through the tunnel:

```bash
./rhino set HTTP_BIND=127.0.0.1
```

In the Cloudflare dashboard, create a tunnel, run the install command it shows on this server, and add a public hostname with type `HTTP` and URL `127.0.0.1:8081`.

⚠️ Use `127.0.0.1:8081`, not the server's IP. Never point a tunnel at phpMyAdmin.

## Adding more websites

```bash
cd /root/docker/rhino-lamp
./rhino site add shop.example.com
```

✅ It ends with the folder for the website's files and its database name. Put your files in that folder as in step 6, and add the domain to your tunnel as in step 8, with the same URL `127.0.0.1:8081`. The [README](README.md#several-websites) has the details.

## Opening phpMyAdmin

It signs in as root by itself, so only the server can open it. On your PC, run this, leave the window open, and go to `http://localhost:8801`:

```bash
ssh -L 8801:127.0.0.1:8801 root@SERVER-IP
```

To open it to your whole network instead, only where you trust every device: `./rhino set PMA_BIND=0.0.0.0`, then go to `http://SERVER-IP:8801`.

## If something goes wrong

```bash
cd /root/docker/rhino-lamp
./rhino doctor
```

It checks everything and says what to do for each `FAIL`.

| You see | What to do |
|---|---|
| `Port 8081 (HTTP_PORT) is already used` | Run the command it suggests, for example `./rhino install HTTP_PORT=8082` |
| `Can't talk to Docker` | Run `sudo -i`, then try again |
| `Databases from an earlier install still exist` | Put your saved `.env` back, or follow one of the choices it lists |
| `403 Forbidden` in the browser | `www` has no index page, or its files aren't readable. `./rhino doctor` says which |
| `./rhino: Permission denied` | `chmod +x rhino` |

**Three rules that avoid most trouble**

1. Use `./rhino set` to change settings, rather than editing `.env`.
2. Use `./rhino update` to update, rather than deleting the folder and downloading it again.
3. Keep a copy of `.env` and your backups somewhere other than this server.
