import os
import sys
import psycopg
from psycopg.rows import dict_row
from mcp.server.fastmcp import FastMCP

DEMO_EMAIL = "demo1@example.com"
mcp = FastMCP("OmVrti PostgreSQL Signals", host="127.0.0.1", port=8001,
              stateless_http=True, json_response=True)

def records(source, query=""):
    query = query.strip()[:200]
    # Parameterized, read-only queries for one fixed local demo identity.
    with psycopg.connect(host="127.0.0.1", port=5432, dbname="omvrti_mvp",
                         user="omvrti_app", password=os.environ["PGPASSWORD"],
                         connect_timeout=5,
                         options="-c default_transaction_read_only=on -c statement_timeout=5000",
                         row_factory=dict_row) as conn:
        with conn.cursor() as cur:
            cur.execute("""
                SELECT s.id, s.source, s.title, s.content, s.sender,
                       s.occurred_at, s.event_start_at, s.event_end_at,
                       s.captured_at, s.is_sample
                FROM public.signals AS s
                JOIN public.users AS u ON s.user_id = u.id
                WHERE u.email = %s AND u.is_active AND s.source = %s
                  AND (%s = '' OR strpos(lower(concat_ws(' ', s.title, s.content, s.sender)), lower(%s)) > 0)
                ORDER BY s.captured_at DESC, s.id DESC
                LIMIT 25
            """, (DEMO_EMAIL, source, query, query))
            return [{k: v.isoformat() if hasattr(v, "isoformat") else v
                     for k, v in row.items()} for row in cur.fetchall()]

@mcp.tool()
def get_slack_messages(query: str = "") -> list[dict]:
    """Search Slack records by optional literal keyword or phrase; empty query returns recent records."""
    return records("slack", query)

@mcp.tool()
def get_calendar_events(query: str = "") -> list[dict]:
    """Search Google Calendar records by optional literal keyword or phrase; empty query returns recent records."""
    return records("google_calendar", query)

if __name__ == "__main__":
    if "--check" in sys.argv:
        slack = records("slack")
        calendar = records("google_calendar")
        print(f"PostgreSQL read OK: {len(slack)} Slack, {len(calendar)} calendar records for {DEMO_EMAIL}")
        if not slack and not calendar:
            print("No records found. Run omvrti-setup.sql or insert data for this demo user.")
    else:
        mcp.run(transport="streamable-http")
