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

docker compose stop mysql >/dev/null 2>&1
refuses "MySQL isn't running" ./rhino backup
[ "$(find "$TMP/backups/$N" -mindepth 1 -maxdepth 1 | wc -l)" = 1 ] || fail "a failed backup left files behind"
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

# Update a real install of the version that had the file mode bug, the way its users will
OLD=bbf8be5
git clone -q --bare "$SRC" "$TMP/up.git"
git -C "$TMP/up.git" update-ref refs/heads/release "$(git -C "$SRC" rev-parse HEAD)"
git clone -q -b release "$TMP/up.git" "$TMP/dev"
git -C "$TMP/up.git" update-ref refs/heads/release "$OLD"
cd /; rm -rf "$DIR"
git clone -q -b release "$TMP/up.git" "$DIR"; cd "$DIR"
./rhino install "COMPOSE_PROJECT_NAME=$N" "BACKUP_DIR=$TMP/backups"
echo "main before" > www/index.php
sql "CREATE TABLE t (v INT); INSERT INTO t VALUES (7);"
release() { # publish a newer version that changes the Python app
  mkdir -p "$TMP/dev/app/$1"; echo "# new" > "$TMP/dev/app/$1/file.py"; echo "# $1" >> "$TMP/dev/app/main.py"
  git -C "$TMP/dev" add -A
  git -C "$TMP/dev" -c user.name=test -c user.email=test@example.com commit -qm "$1"
  git -C "$TMP/dev" push -q origin release
}
for v in from_old from_new; do
  release "$v"; sleep 1; ./rhino update
  [ -f "app/$v/file.py" ] || fail "the update didn't arrive"
  [ -z "$(find app bin config/php config/mysql ! -perm -044)" ] || fail "the update left files that services can't read"
  [ "$(web "")" = "main before" ] || fail "the update changed the website"
  [ "$(sql "SELECT v FROM t")" = 7 ] || fail "the update lost data"
  has "$(web api/status)" '"mysql":{"ok":true' || fail "the Python API broke in the update"
done
[ "$(stat -c %a .env)" = 600 ] || fail "the update made the passwords readable"
./rhino doctor
pass "updating keeps everything working, also from the version with the bug"
printf '\nAll tests passed.\n'
