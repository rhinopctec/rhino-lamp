#!/usr/bin/env bash
# Installs Rhino LAMP for real in a temporary folder, then replays the mistakes that
# broke earlier versions. Needs Docker and free ports. It only touches installs named
# rhino-smoke. Run: tests/smoke.sh
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; DIR="$TMP/rhino-lamp"
N=rhino-smoke

pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; (cd "$DIR" && docker compose ps -a && docker compose logs --tail 40) || true; exit 1; }
has() { printf '%s' "$1" | grep -- "$2" >/dev/null; }
refuses() { # refuses "text in the error" command...
  local want="$1" out; shift
  if out="$("$@" 2>&1 </dev/null)"; then fail "should have refused: $*"; fi
  has "$out" "$want" || fail "refused, but without saying '$want': $out"
}
fresh_copy() { mkdir -p "$DIR"; git -C "$SRC" archive HEAD | tar -x -C "$DIR"; cd "$DIR"; }
cleanup() { cd /; if [ -x "$DIR/rhino" ]; then "$DIR/rhino" wipe "COMPOSE_PROJECT_NAME=$N" --yes >/dev/null 2>&1 || true; fi; rm -rf "$TMP" || true; }
trap cleanup EXIT
site() { curl -s -m 20 -H "Host: $1" "http://127.0.0.1:8081/${2:-}"; }
web() { curl -fsS -m 20 "http://127.0.0.1:8081/$1"; }
sql() { docker compose exec -T mysql sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mysql -N -uroot app' <<< "$1"; }
pg() { docker compose exec -T postgres sh -c 'exec psql -qAt -U "$POSTGRES_USER" -d "$POSTGRES_DB"' <<< "$1"; }

fresh_copy
refuses "letters, numbers" ./rhino install 'MYSQL_PASSWORD=pa$word2027'
[ ! -f .env ] || fail "a refused install left a .env behind"
pass "a password with a dollar sign is refused"
refuses "isn't installed" ./rhino start
refuses "Unknown setting" ./rhino install NOPE=1
refuses "Two settings" ./rhino install "COMPOSE_PROJECT_NAME=$N" HTTP_PORT=9000 PMA_PORT=9000
[ ! -f .env ] || fail "a refused install left a .env behind"
pass "bad settings are refused before anything starts"

if out="$(docker compose config 2>&1)"; then fail "compose ran without passwords"; fi
has "$out" "rhino install" || fail "no hint to run ./rhino install: $out"
pass "plain docker compose without settings points to ./rhino install"

./rhino install "COMPOSE_PROJECT_NAME=$N" "BACKUP_DIR=$TMP/backups" MYSQL_ROOT_PASSWORD=testroot MYSQL_PASSWORD=testuser
pass "install"

page="$(web "")"
for s in MySQL Redis PostgreSQL "Python API"; do
  has "$(printf '%s' "$page" | grep "<tr><td>$s</td>")" Connected || fail "status page: $s not connected"
done
if has "$page" 'class="b no"'; then fail "status page shows something red: $(printf '%s' "$page" | grep 'class="b no"')"; fi
pass "website answers, and PHP reaches every service"
has "$(web api/status)" '"mysql":{"ok":true' || fail "Python API can't reach MySQL"
pass "Python API"
headers="$(curl -sI -m 20 http://127.0.0.1:8081/)"
if has "$headers" 'Apache/'; then fail "Apache shows its version"; fi
[ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8081/.env)" = 403 ] || fail ".env not blocked"
has "$(docker compose logs web)" 'GET /api/status' || fail "visits don't show in the logs"
pass "Apache hides its version, blocks dotfiles and logs visits"

# A visitor can't pose as a private address, but a trusted proxy can report a public one
has "$(curl -s -H 'CF-Connecting-IP: 8.8.8.8' http://127.0.0.1:8081/)" '^Rhino LAMP is running' || fail "tunnel visitors see the status page"
pass "tunnel visitors get their real IP, not the status page"

[ "$(docker compose port phpmyadmin 80)" = 127.0.0.1:8801 ] || fail "phpMyAdmin isn't private by default"
has "$(curl -sL -c "$TMP/c" -b "$TMP/c" http://127.0.0.1:8801/)" 'root@' || fail "phpMyAdmin didn't sign in as root"
pass "phpMyAdmin is private by default and signs in by itself"
./rhino set PMA_BIND=0.0.0.0 >/dev/null
[ "$(docker compose port phpmyadmin 80)" = 0.0.0.0:8801 ] || fail "PMA_BIND had no effect"
pass "PMA_BIND=0.0.0.0 opens phpMyAdmin to the network"

refuses "different" ./rhino set REDIS_PORT=8801 MYSQL_PASSWORD=shouldnotstick
grep -qx MYSQL_PASSWORD=testuser .env || fail "a refused change was saved"
./rhino set MYSQL_ROOT_PASSWORD=newroot MYSQL_PASSWORD=newuser POSTGRES_PASSWORD=newpg REDIS_PASSWORD=newredis >/dev/null
if has "$(web "")" 'class="b no"'; then fail "a service broke after changing passwords"; fi
pass "passwords change in the databases and in .env together"

sql "CREATE TABLE t (v INT); INSERT INTO t VALUES (42);"
pg "CREATE TABLE t (v INT); INSERT INTO t VALUES (42);"
echo '<?php echo "my own site";' > www/index.php
./rhino backup
b="$(ls -d "$TMP/backups/$N"/20*)"
sql "DROP TABLE t;"; pg "DROP TABLE t;"; echo gone > www/index.php
./rhino set MYSQL_ROOT_PASSWORD=newer MYSQL_PASSWORD=newer2 >/dev/null
./rhino restore "$b" --yes
[ "$(sql 'SELECT v FROM t')" = 42 ] || fail "MySQL data not restored"
[ "$(pg 'SELECT v FROM t')" = 42 ] || fail "PostgreSQL data not restored"
[ "$(web "")" = "my own site" ] || fail "website not restored"
has "$(web api/status)" '"mysql":{"ok":true' || fail "password mismatch after restore"
pass "backup and restore"

# ---- Several websites
refuses "a domain name" ./rhino site add http://shop.test/
refuses "a domain name" ./rhino site add ../www.test
./rhino site add shop.test www.shop.test
./rhino site add blog.test
for s in shop.test blog.test; do
  has "$(site $s)" "<h1>$s is ready" || fail "$s doesn't show its own page: $(site $s)"
  has "$(site $s)" "Database: connected" || fail "$s can't use its database"
done
has "$(site WWW.shop.test:8081)" "shop.test is ready" || fail "the second name of shop.test doesn't work"
[ "$(web "")" = "my own site" ] || fail "adding websites changed the main one"
refuses "already used" ./rhino site add www.shop.test
has "$(./rhino site list)" "blog_test" || fail "site list is incomplete"
pass "websites show their own pages, next to the main one"

cat > "$TMP/t.php" <<'PHP'
<?php
mysqli_report(MYSQLI_REPORT_OFF);
session_start();
$_SESSION["n"] = ($_SESSION["n"] ?? 0) + 1;
$m = mysqli_connect("mysql", getenv("MYSQL_USER"), getenv("MYSQL_PASSWORD"));
foreach (["app", "shop_test", "blog_test", "shopxtest"] as $d) echo $d, "=", mysqli_select_db($m, $d) ? "open" : "closed", " ";
echo "visits=", $_SESSION["n"], " https=", $_SERVER["HTTPS"] ?? "off";
PHP
for d in shop.test blog.test; do cp "$TMP/t.php" "sites/$d/t.php"; chmod 644 "sites/$d/t.php"; done
sql "CREATE DATABASE shopxtest;"
out="$(site shop.test t.php)"
[ "$out" = "app=closed shop_test=open blog_test=closed shopxtest=closed visits=1 https=off" ] || fail "shop.test: $out"
out="$(site blog.test t.php)"
[ "$out" = "app=closed shop_test=closed blog_test=open shopxtest=closed visits=1 https=off" ] || fail "blog.test: $out"
sid="$(curl -si -H 'Host: shop.test' http://127.0.0.1:8081/t.php | sed -n 's/.*PHPSESSID=\([^;]*\).*/\1/p')"
has "$(curl -s -b "PHPSESSID=$sid" -H 'Host: shop.test' http://127.0.0.1:8081/t.php)" "visits=2" || fail "sessions don't last"
has "$(curl -s -b "PHPSESSID=$sid" -H 'Host: blog.test' http://127.0.0.1:8081/t.php)" "visits=1" || fail "a session of one website works on another"
has "$(curl -s -H 'X-Forwarded-Proto: https' -H 'Host: shop.test' http://127.0.0.1:8081/t.php)" "https=on" || fail "HTTPS through a tunnel isn't passed on"
pass "each website only opens its own database and sessions"

[ "$(site nobody.test)" = "my own site" ] || fail "without MAIN_DOMAINS, other names should show the main website"
refuses "domain names" ./rhino set "MAIN_DOMAINS=https://main.test"
./rhino set "MAIN_DOMAINS=main.test www.main.test" >/dev/null
has "$(site nobody.test)" "404" || fail "an unknown name shows a website"
for s in main.test www.main.test:8081 192.0.2.1 127.0.0.1:8081; do [ "$(site $s)" = "my own site" ] || fail "$s should show the main website"; done
has "$(site blog.test)" "blog.test is ready" || fail "MAIN_DOMAINS broke another website"
refuses "already used" ./rhino site add www.main.test
pass "unknown names get a 404 once MAIN_DOMAINS is set"

ssql() { docker compose exec -T mysql sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mysql -N -uroot "$1"' sh "$1" <<< "$2"; }
ssql shop_test "CREATE TABLE t (v INT); INSERT INTO t VALUES (1);"
ssql blog_test "CREATE TABLE t (v INT); INSERT INTO t VALUES (1);"
sleep 1; ./rhino backup
b="$(ls -d "$TMP/backups/$N"/20* | tail -n 1)"
ssql shop_test "UPDATE t SET v = 2;"; ssql blog_test "UPDATE t SET v = 2;"; echo changed > sites/shop.test/index.php
./rhino site restore shop.test "$b" --yes
[ "$(ssql shop_test "SELECT v FROM t")/$(ssql blog_test "SELECT v FROM t")" = 1/2 ] || fail "restoring one website touched the wrong data"
has "$(site shop.test)" "Database: connected" || fail "shop.test is broken after its restore"
refuses "Nothing was changed" ./rhino site remove shop.test
./rhino site remove shop.test --yes
[ ! -e sites/shop.test ] || fail "site remove left the files"
if has "$(sql "SHOW DATABASES")" shop_test; then fail "site remove left the database"; fi
has "$(site shop.test)" 404 || fail "a removed website still answers"
r="$(ls -d "$TMP/backups/$N"/removed-shop.test-*)"
./rhino site restore shop.test "$r" --yes
has "$(site shop.test)" "Database: connected" || fail "a removed website didn't come back"
[ "$(ssql shop_test "SELECT v FROM t")" = 1 ] || fail "the data of a removed website didn't come back"
pass "one website can be removed and restored without touching the others"

# A full restore: blog.test is gone, and new.test is newer than the backup
./rhino site remove blog.test --yes >/dev/null
./rhino site add new.test >/dev/null
./rhino restore "$b" --yes
for s in shop.test blog.test new.test; do has "$(site $s)" "Database: connected" || fail "$s is broken after a full restore"; done
[ "$(ssql blog_test "SELECT v FROM t")" = 1 ] || fail "blog.test data not restored"
./rhino doctor
mv sites/new.test away
if out="$(./rhino doctor 2>&1)"; then fail "doctor missed a missing website folder"; fi
has "$out" "folder of new.test is missing" || fail "doctor doesn't name the missing folder"
./rhino site remove new.test --yes >/dev/null
pass "a full restore brings every website back, and newer ones keep working"

n="$(find "$TMP/backups/$N" -mindepth 1 -maxdepth 1 | wc -l)"
docker compose stop mysql >/dev/null 2>&1
refuses "MySQL isn't running" ./rhino backup
[ "$(find "$TMP/backups/$N" -mindepth 1 -maxdepth 1 | wc -l)" = "$n" ] || fail "a failed backup left files behind"
if ./rhino doctor >/dev/null 2>&1; then fail "doctor missed a stopped database"; fi
./rhino start >/dev/null
pass "a failed backup says so, and doctor notices a stopped database"

# The big one: the folder is deleted and downloaded again while everything is running
cp .env "$TMP/saved.env"
cd /; rm -rf "$DIR"; fresh_copy
refuses "earlier install" ./rhino install "COMPOSE_PROJECT_NAME=$N"
[ ! -f .env ] || fail "a refused install left a .env behind"
cp "$TMP/saved.env" .env
has "$(./rhino doctor 2>&1 || true)" "website folder" || fail "doctor missed the replaced website folder"
./rhino install
if has "$(web "")" 'class="b no"'; then fail "not healthy after re-cloning"; fi
[ "$(sql 'SELECT v FROM t')" = 42 ] || fail "MySQL data lost with the folder"
[ "$(pg 'SELECT v FROM t')" = 42 ] || fail "PostgreSQL data lost with the folder"
pass "deleting and re-cloning the folder while running loses no data"

mv www gone
if docker compose up -d --force-recreate web >/dev/null 2>&1; then fail "a missing www folder was silently recreated"; fi
[ ! -e www ] || fail "Docker created an empty www folder"
mv gone www; ./rhino start >/dev/null
pass "a missing website folder is an error, not an empty site"

./rhino doctor
refuses "Nothing was changed" ./rhino wipe
./rhino wipe --yes
if docker volume inspect "${N}_mysql-data" >/dev/null 2>&1; then fail "wipe left the database"; fi
pass "wipe"

# Upgrade a real install of the version before several websites, the way its users will
OLD=bbf8be5
git clone -q --bare "$SRC" "$TMP/up.git"
git -C "$TMP/up.git" update-ref refs/heads/release "$OLD"
cd /; rm -rf "$DIR"
git clone -q -b release "$TMP/up.git" "$DIR"; cd "$DIR"
./rhino install "COMPOSE_PROJECT_NAME=$N" "BACKUP_DIR=$TMP/backups"
echo "main before" > www/index.php
sql "CREATE TABLE t (v INT); INSERT INTO t VALUES (7);"
git -C "$TMP/up.git" update-ref refs/heads/release "$(git -C "$SRC" rev-parse HEAD)"
./rhino update
[ "$(web "")" = "main before" ] || fail "the update changed the main website"
[ "$(sql "SELECT v FROM t")" = 7 ] || fail "the update lost data"
has "$(web api/status)" '"mysql":{"ok":true' || fail "the Python API broke in the update"
[ -z "$(find app sites bin config/php config/mysql ! -perm -044)" ] || fail "the update left files that services can't read"
./rhino site add after.test >/dev/null
has "$(site after.test)" "Database: connected" || fail "can't add a website after updating"
./rhino doctor
pass "upgrading an existing install keeps it working"
printf '\nAll tests passed.\n'
