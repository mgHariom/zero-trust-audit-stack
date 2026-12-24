#!/usr/bin/env bash
set -euo pipefail

APP_DB_PASS="$(cat /run/secrets/app_db_password)"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-SQL
    CREATE USER app_user WITH PASSWORD '${APP_DB_PASS}';
    REVOKE ALL ON DATABASE ${POSTGRES_DB} FROM PUBLIC;
    GRANT CONNECT ON DATABASE ${POSTGRES_DB} TO app_user;
    GRANT USAGE ON SCHEMA public TO app_user;
    GRANT SELECT, INSERT ON TABLE audit_events TO app_user;
    GRANT USAGE, SELECT ON SEQUENCE audit_events_id_seq TO app_user;
SQL
