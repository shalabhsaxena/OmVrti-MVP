#!/usr/bin/env python3
"""Slack Socket Mode -> terminal preview -> explicit approval -> PostgreSQL."""
import os
import queue
import threading
from datetime import datetime, timezone
from slack_bolt import App
from slack_bolt.adapter.socket_mode import SocketModeHandler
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


def slack_signal(event, workspace):
    ts = event["ts"]
    channel = event["channel"]
    sender = event.get("user")
    text = event.get("text", "")
    captured = utc_now()
    try:
        occurred = datetime.fromtimestamp(float(ts), tz=timezone.utc)
    except (TypeError, ValueError, OverflowError):
        occurred = None
    payload = {
        "workspace": workspace, "user": sender, "channel": channel,
        "text": text, "ts": ts, "captured_at": captured.isoformat()
    }
    return {
        "external_id": f"{workspace}:{channel}:{ts}", "signal_type": "message",
        "title": channel, "content": text, "sender": sender, "occurred_at": occurred,
        "captured_at": captured, "raw_payload": payload
    }

def main():
    # Same token environment variables as the already working listener.
    for key in ("SLACK_BOT_TOKEN", "SLACK_APP_TOKEN"):
        if not os.environ.get(key):
            raise SystemExit(f"Missing {key}. Export the token as in your existing Slack test.")
    db = SignalDatabase("slack")
    app = App(token=os.environ["SLACK_BOT_TOKEN"])
    pending = queue.Queue()
    only_channel = os.environ.get("SLACK_CHANNEL_ID")

    @app.event("message")
    def capture_message(event):
        if event.get("subtype") or event.get("bot_id"):
            return
        if only_channel and event.get("channel") != only_channel:
            return
        if not event.get("ts") or not event.get("channel"):
            return
        # Never wait for input in Slack's event callback.
        pending.put(slack_signal(event, str(event.get("team") or "local")))

    def approval_worker():
        while True:
            signal = pending.get()
            payload = signal["raw_payload"]
            try:
                db.approve_and_save("Slack", signal, {
                    "Channel ID": payload["channel"], "Sender ID": signal["sender"],
                    "Message": signal["content"], "Message time": signal["occurred_at"],
                    "Captured at": signal["captured_at"],
                })
            except EOFError:
                print("Terminal input closed. No further records will be saved.", flush=True)
                return

    # The original SocketModeHandler.start() is unchanged; approvals happen
    # on a dedicated worker to avoid blocking Slack event delivery.
    threading.Thread(target=approval_worker, daemon=True).start()
    print("Slack listener running. Send a message in #signal-test. Ctrl+C to stop.", flush=True)
    if only_channel:
        print(f"Restricted to channel ID: {only_channel}", flush=True)
    try:
        SocketModeHandler(app, os.environ["SLACK_APP_TOKEN"]).start()
    except KeyboardInterrupt:
        print("\nSlack listener stopped. Unapproved messages were not saved.", flush=True)

if __name__ == "__main__":
    main()
