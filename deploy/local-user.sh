#!/usr/bin/env bash
# Runs only during first initialization of the local Compose database.
psql --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" --set=ON_ERROR_STOP=1 <<'SQL'
\getenv app_password LOCAL_APP_PASSWORD
CREATE ROLE inventory_app LOGIN PASSWORD :'app_password' IN ROLE inventory_rw;
SQL
