#!/usr/bin/env bash
# Reset only the dedicated OmVrti demo's captured signals.
# Preserves the database, users, connection rows, schema and credentials.
set -euo pipefail

if [[ $# -gt 1 ]] || [[ $# -eq 1 && "$1" != "--confirmed" ]]; then
  echo "Usage: $0 [--confirmed]"
  exit 2
fi
command -v psql >/dev/null || { echo "psql is missing from PATH."; exit 1; }
if [[ -z "${PGPASSWORD:-}" ]]; then
  echo "PGPASSWORD is missing. Run source ~/.zshrc in your terminal first."
  exit 1
fi

echo "Target: localhost:5432 / omvrti_mvp / omvrti_app"
echo "This deletes ALL sample and live records in public.signals."
echo "It also clears source connection status and capture timestamps."
echo "The database, tables, demo accounts and connection rows remain intact."
if [[ "${1:-}" != "--confirmed" ]]; then
  read -r -p "Clean the OmVrti database now? [y/N]: " answer
  case "$answer" in y|Y|yes|YES|Yes) ;; *) echo "Cancelled; nothing changed."; exit 0;; esac
fi

psql -X -w -h localhost -p 5432 -U omvrti_app -d omvrti_mvp   -v ON_ERROR_STOP=1 <<'SQL'
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$
BEGIN
  IF current_database() <> 'omvrti_mvp' THEN
    RAISE EXCEPTION 'Wrong database; reset aborted';
  END IF;
END $$;

TRUNCATE TABLE public.signals RESTART IDENTITY;
UPDATE public.connections
SET status = 'disconnected',
    external_account_id = NULL,
    connected_at = NULL,
    last_capture_at = NULL;
COMMIT;

SELECT 'users' AS table_name, count(*) AS records FROM public.users
UNION ALL
SELECT 'connections', count(*) FROM public.connections
UNION ALL
SELECT 'signals', count(*) FROM public.signals;
SQL

echo "OmVrti database reset complete. Refresh DBeaver to see the empty signals table."
