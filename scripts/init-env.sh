#!/usr/bin/env sh
# Creates .env from sample.env with strong random passwords.
set -eu
cd "$(dirname "$0")/.."

if [ -f .env ]; then
  echo ".env already exists - not overwriting. Delete it first if you want a fresh one."
  exit 1
fi

gen() { openssl rand -base64 36 | tr -dc 'A-Za-z0-9' | head -c 32; }

cp sample.env .env
for key in MYSQL_ROOT_PASSWORD MYSQL_PASSWORD REDIS_PASSWORD POSTGRES_PASSWORD; do
  sed -i "s|^${key}=CHANGE_ME$|${key}=$(gen)|" .env
done
chmod 600 .env
mkdir -p data/mysql data/postgres data/redis logs/apache2 backups

echo "Created .env with random passwords (readable by root only)."
echo "Save a copy of .env in your password manager - it holds every database password."
