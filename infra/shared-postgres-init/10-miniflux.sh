#!/usr/bin/env bash
# Creates Miniflux's role and database. Runs once, when /data/postgres is empty
# (the image runs /docker-entrypoint-initdb.d only on a fresh data folder).
# For a database added later, run the same SQL by hand: see docs/feeds.md.
set -euo pipefail

: "${MINIFLUX_DB_PASSWORD:?set MINIFLUX_DB_PASSWORD in infra/.env}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
    -v pw="$MINIFLUX_DB_PASSWORD" <<'SQL'
CREATE ROLE miniflux LOGIN PASSWORD :'pw';
CREATE DATABASE miniflux OWNER miniflux;
SQL
