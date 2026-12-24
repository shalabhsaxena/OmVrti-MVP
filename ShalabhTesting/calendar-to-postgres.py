#!/usr/bin/env python3
"""Google Calendar change listener: preview -> approve -> PostgreSQL."""
import argparse
import os
import time
from datetime import datetime, timezone
from pathlib import Path

from google.auth.transport.requests import Request
from google.oauth2.credentials import Credentials
from google_auth_oauthlib.flow import InstalledAppFlow
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError
# Standalone PostgreSQL configuration and insertion logic.
import getpass
import os
from datetime import datetime, timezone
import psycopg2
from psycopg2.extras import Json
from contextlib import closing

DB_HOST = "localhost"
DB_PORT = 5432
DB_NAME = "omvrti_mvp"
DB_USER = "omvrti_app"
DEMO_EMAIL = "demo1@example.com"

def utc_now():
    return datetime.now(timezone.utc)

def visible(value):
    """Keep captured text readable without allowing terminal control escapes."""
    text = "" if value is None else str(value)
    return "".join(ch if ch in "\n\t" or (ch.isprintable() and ch != "\x1b") else repr(ch)[1:-1] for ch in text)

class SignalDatabase:
    def __init__(self, source):
        self.source = source
        self.password = os.environ.get("PGPASSWORD") or getpass.getpass("PostgreSQL password for omvrti_app: ")
        with closing(self.connect()) as conn, conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT c.id FROM public.connections c
                    JOIN public.users u ON u.id = c.user_id
                    WHERE u.email = %s AND u.is_active AND c.source = %s
                """, (DEMO_EMAIL, source))
                if cur.fetchone() is None:
                    raise RuntimeError("Demo user/source missing. Run omvrti-setup.sql first.")
        print(f"PostgreSQL connection verified | User: {DEMO_EMAIL} | Source: {source}", flush=True)

    def connect(self):
        return psycopg2.connect(host=DB_HOST, port=DB_PORT, dbname=DB_NAME,
                                user=DB_USER, password=self.password, connect_timeout=5)

    def approve_and_save(self, label, signal, details):
        print("\n" + "=" * 68)
        print(f"  NEW {label.upper()} SIGNAL CAPTURED")
        print("=" * 68)
        for key, value in details.items():
            lines = visible(value).splitlines() or [""]
            print(f"  {key:<15} {lines[0]}")
            for line in lines[1:]:
                print(" " * 18 + line)
        print(f"  {'Database user':<15} {DEMO_EMAIL}")
        print("-" * 68, flush=True)
        while True:
            answer = input("Send this record to PostgreSQL? [y/N]: ").strip().lower()
            if answer in ("n", "no", ""):
                print("SKIPPED — nothing written to PostgreSQL.", flush=True)
                return
            if answer not in ("y", "yes"):
                print("Please enter y or n.")
                continue
            try:
                record_id = self.save(signal)
            except psycopg2.Error as exc:
                print(f"DATABASE WRITE FAILED: {exc.__class__.__name__}: {visible(exc)}", flush=True)
                print("No successful commit was confirmed. The next attempt is safe to repeat.")
                continue
            print(f"SAVED — signals.id = {record_id} | {self.source} | {DEMO_EMAIL}", flush=True)
            print("Refresh the signals table in DBeaver, or search in the MCP chatbot.", flush=True)
            return

    def save(self, signal):
        # Only save explicitly approved records; one transaction and one user.
        with closing(self.connect()) as conn, conn:
            with conn.cursor() as cur:
                cur.execute("""
                    INSERT INTO public.signals
                        (connection_id,user_id,source,external_id,signal_type,title,content,
                         sender,occurred_at,event_start_at,event_end_at,captured_at,raw_payload,is_sample)
                    SELECT c.id,c.user_id,c.source,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,false
                    FROM public.connections c
                    JOIN public.users u ON u.id=c.user_id
                    WHERE u.email=%s AND u.is_active AND c.source=%s
                    ON CONFLICT (connection_id,external_id) DO UPDATE SET
                        signal_type=EXCLUDED.signal_type, title=EXCLUDED.title,
                        content=EXCLUDED.content, sender=EXCLUDED.sender,
                        occurred_at=EXCLUDED.occurred_at, event_start_at=EXCLUDED.event_start_at,
                        event_end_at=EXCLUDED.event_end_at, captured_at=EXCLUDED.captured_at,
                        raw_payload=EXCLUDED.raw_payload, is_sample=false
                    RETURNING id, connection_id, captured_at
                """, (
                    signal["external_id"], signal["signal_type"], signal.get("title"),
                    signal.get("content", ""), signal.get("sender"), signal.get("occurred_at"),
                    signal.get("event_start_at"), signal.get("event_end_at"),
                    signal.get("captured_at") or utc_now(), Json(signal.get("raw_payload", {})),
                    DEMO_EMAIL, self.source
                ))
                row = cur.fetchone()
                if not row:
                    raise RuntimeError("Demo connection disappeared. Run the database setup again.")
                cur.execute("UPDATE public.connections SET last_capture_at=GREATEST(last_capture_at,%s) WHERE id=%s",
                            (row[2], row[1]))
                return row[0]
                # The context manager commits before returning to the caller.


HERE = Path(__file__).resolve().parent
SCOPES = ["https://www.googleapis.com/auth/calendar.readonly"]
CREDENTIALS = HERE / "credentials.json"
TOKEN = HERE / "calendar-token.json"


def authorize():
    creds = None
    if TOKEN.exists():
        creds = Credentials.from_authorized_user_file(str(TOKEN), SCOPES)
    if not creds or not creds.valid:
        if creds and creds.expired and creds.refresh_token:
            creds.refresh(Request())
        else:
            if not CREDENTIALS.exists():
                raise SystemExit("Place credentials.json next to this script first.")
            flow = InstalledAppFlow.from_client_secrets_file(str(CREDENTIALS), SCOPES)
            creds = flow.run_local_server(port=0)
        fd = os.open(TOKEN, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            os.fchmod(f.fileno(), 0o600)
            f.write(creds.to_json())
    return creds


def fetch_changes(service, calendar_id, sync_token=None):
    """Read every page before advancing the synchronization cursor."""
    params = dict(calendarId=calendar_id, showDeleted=True, maxResults=2500)
    if sync_token:
        params["syncToken"] = sync_token
    changes = []
    while True:
        response = service.events().list(**params).execute()
        changes.extend(response.get("items", []))
        if response.get("nextPageToken"):
            params["pageToken"] = response["nextPageToken"]
        else:
            return changes, response["nextSyncToken"]


def normalize(event, calendar_id):
    return {
        "source": "google_calendar",
        "signal_type": "calendar_event",
        "external_event_id": event["id"],
        "calendar_id": calendar_id,
        "status": event.get("status", "confirmed"),
        "title": event.get("summary", ""),
        "description": event.get("description", ""),
        "location": event.get("location", ""),
        "start": event.get("start", {}),
        "end": event.get("end", {}),
        "updated": event.get("updated"),
        "captured_at": datetime.now(timezone.utc).isoformat(),
    }


def parse_time(value):
    if not value:
        return None
    try:
        if isinstance(value, dict):
            if value.get("dateTime"):
                value = value["dateTime"]
            elif value.get("date"):
                # All-day calendar dates have no instant. Keep original dates in raw payload.
                return None
            else:
                return None
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)
    except (ValueError, TypeError, AttributeError):
        return None


def calendar_signal(normalized, event, calendar_id):
    title = normalized["title"] or "(Untitled calendar event)"
    status = normalized["status"]
    content = normalized["description"]
    if normalized["location"]:
        content += "\nLocation: " + normalized["location"]
    # Preserve date-only start/end in searchable text, as well as raw metadata.
    if normalized["start"].get("date"):
        content += "\nAll-day: " + normalized["start"]["date"]
    if normalized["end"].get("date"):
        content += " to " + normalized["end"]["date"]
    if status != "confirmed":
        content += "\nStatus: " + status
    organizer = event.get("organizer", {}).get("email")
    payload = {**normalized, "organizer": organizer}
    return {
        "external_id": f"{calendar_id}:{normalized['external_event_id']}",
        "signal_type": "calendar_event", "title": title, "content": content.strip(),
        "sender": organizer, "occurred_at": parse_time(normalized["updated"]),
        "event_start_at": parse_time(normalized["start"]), "event_end_at": parse_time(normalized["end"]),
        "captured_at": parse_time(normalized["captured_at"]), "raw_payload": payload,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--calendar-id", default="primary")
    parser.add_argument("--interval", type=int, default=30)
    args = parser.parse_args()
    if args.interval < 5:
        parser.error("--interval must be at least 5 seconds")
    db = SignalDatabase("google_calendar")
    service = build("calendar", "v3", credentials=authorize(), cache_discovery=False)
    # Baseline existing events without printing them.
    _, cursor = fetch_changes(service, args.calendar_id)
    print(f"Listening to calendar {args.calendar_id!r} every {args.interval}s.")
    print("Create, update or cancel a test event. Press Ctrl+C to stop.", flush=True)
    while True:
        time.sleep(args.interval)
        try:
            events, next_cursor = fetch_changes(service, args.calendar_id, cursor)
            for event in events:
                normalized = normalize(event, args.calendar_id)
                signal = calendar_signal(normalized, event, args.calendar_id)
                db.approve_and_save("Google Calendar", signal, {
                    "Title": signal["title"], "Status": normalized["status"],
                    "Calendar": args.calendar_id, "Organizer": signal["sender"],
                    "Description": normalized["description"], "Location": normalized["location"],
                    "Starts": normalized["start"].get("dateTime") or normalized["start"].get("date"),
                    "Ends": normalized["end"].get("dateTime") or normalized["end"].get("date"),
                    "Captured at": signal["captured_at"],
                })
            cursor = next_cursor
        except HttpError as exc:
            if exc.resp.status == 410:
                print("Sync cursor expired; rebuilding baseline. Changes during recovery may not be printed.",
                      flush=True)
                _, cursor = fetch_changes(service, args.calendar_id)
            elif exc.resp.status in (429, 500, 502, 503, 504):
                print(f"Temporary Google API error {exc.resp.status}; retrying.", flush=True)
                time.sleep(args.interval)
            else:
                raise


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nCalendar listener stopped.")
