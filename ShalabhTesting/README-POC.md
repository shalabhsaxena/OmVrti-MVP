# OmVrti MVP — Local Proof of Concept (PoC)

**Owner:** Shalabh Saxena  
**PoC developed and exercised:** December 23, 2026  
**Project folder:** `OmVrti-MVP/ShalabhTesting/`  
**Purpose:** Demonstrate authorized signal capture, centralized PostgreSQL storage, and retrieval through a real MCP server before integrating these capabilities into a complete mobile/enterprise MVP.

> This is a working local PoC, not a complete or production-ready MVP. The React Native login screen is a UI smoke test. The two signal listeners deliberately request manual approval before saving a record.

## 1. Quick start — the complete guided demo

From the existing `ShalabhTesting` folder, after stopping earlier demo processes:

```bash
source ~/.zshrc
chmod +x build-OmVrtiMVP.sh clean-OmVrtiDB.sh
./build-OmVrtiMVP.sh
```

The launcher asks for confirmation at each stage and opens separate macOS Terminal windows for the mobile app, Slack, Google Calendar, and MCP chatbot. Keep the service terminals open during the demo.

1. **Clean PostgreSQL?** Choose yes for a fresh demonstration; this deletes all captured/sample signal records, but retains users, source connections and schema.
2. **Launch iOS and Android?** Wait until both OmVrti login screens appear.
3. **Launch Slack?** In Slack, send a fresh message to the test channel, for example: `Trip to Bombay`. The Slack terminal prints the captured message; enter `y` to save it.
4. **Launch Google Calendar?** Wait for the initial synchronization baseline to complete. Create a new event. The Calendar terminal prints the captured event; enter `y` to save it.
5. **Open DBeaver?** Refresh the PostgreSQL `signals` table and inspect the new records.
6. **Launch the MCP chatbot?** In the React web UI, click **Connect**, then search for the words used in the Slack message or Calendar event.

When stopping the demo, press **Ctrl+C** in each service terminal. The master launcher is an orchestration script, not a process supervisor; completing/stopping it does not automatically stop the independently opened services.

## 2. Architecture

```mermaid
flowchart TD
    S[Slack test workspace and channel] -->|Socket Mode message event| SL[Python Slack listener]
    GC[Google Calendar] -->|OAuth and incremental polling| CL[Python Calendar listener]
    SL --> P[Terminal preview and manual approval]
    CL --> P
    P -->|Yes: parameterized SQL insert or upsert| DB[(Local PostgreSQL)]
    DB -->|Read-only SQL; fixed demo user| MCP[Python MCP server]
    MCP <-->|Streamable HTTP MCP| API[FastAPI gateway and MCP client]
    API <-->|REST via Vite proxy| CHAT[React web chatbot]
    DB <--> VIEW[DBeaver database inspection]
    MOB[React Native login UI - iOS and Android]
    METRO[Expo / Metro] --> MOB
```

The mobile login UI is currently a separate smoke test, **not connected to the database, API or MCP**.

### Data flow

- Slack or Google Calendar emits/exposes a new authorized signal.
- The corresponding Python listener captures and displays the record in its terminal.
- A human approves or skips storage. Approval writes the record to PostgreSQL; declining writes nothing.
- Source identity and external ID identify a record. Repeated saves of the same external ID update the existing signal instead of duplicating it.
- The React chatbot sends a request to the FastAPI gateway, which discovers and calls the MCP tools.
- The MCP server performs read-only, parameterized SQL queries scoped to `demo1@example.com` and returns the matching records.
- The UI displays the results. If no record matches, the chatbot gives a friendly no-results message rather than an empty tool trace.

No LLM, vector database, embeddings, RAG, remote deployment or cloud database is involved.

## 3. Files and folders

```text
ShalabhTesting/
├── README-POC.md              # This runbook
├── build-OmVrtiMVP.sh         # Interactive, multi-terminal demo launcher
├── clean-OmVrtiDB.sh          # Clear captured data (asks for confirmation)
├── omvrti-setup.sql           # DDL, five demo users, source entries, sample signals
├── slack-to-postgres.py       # Standalone Slack listener + PostgreSQL write
├── calendar-to-postgres.py    # Standalone calendar listener + PostgreSQL write
├── expo-launch-test.sh        # iOS and Android smoke-test launcher
├── expo-launch-test/          # Generated React Native project (Expo SDK 54)
├── mcp-chat-test.sh           # Generates and launches web UI, gateway, MCP server
├── mcp-chat-test/             # Generated React/Python project
│   ├── server.py             # FastMCP tools, psycopg read-only queries
│   ├── gateway.py            # FastAPI REST gateway + MCP client
│   ├── src.jsx               # React chatbot
│   ├── style.css
│   ├── vite.config.js
│   ├── package.json
│   ├── .venv/                # Dedicated Python 3.12 environment
│   └── logs/                 # Local test logs
├── .expo-smoke-test/          # Local emulator/Metro assets and logs (hidden)
├── credentials.json           # LOCAL SECRET: Google OAuth client configuration
└── calendar-token.json        # LOCAL SECRET: Google OAuth authorization token
```

The current Slack and Calendar scripts are self-contained. They do not import `signal_db.py` or depend on the chatbot virtual environment. Older scripts and backups are not needed for a normal demo.

**Important:** The master and component launchers reuse the existing app folders. The Expo launcher writes the dedicated login-test `App.js`; the MCP launcher regenerates `server.py`, `gateway.py` and `src.jsx`, creating backups of the previous versions. If editing the generated source directly, retain changes in the launcher or they may be replaced on the next run.

## 4. Local environment and ports

| Component | Location / Version | Purpose |
|---|---|---|
| macOS + Homebrew | Local Mac | Development and demo |
| PostgreSQL | 17.12 (Homebrew at time of PoC) | Relational data store |
| DBeaver Community | Local desktop app | Inspect database and run SQL |
| Node.js / npm | v20.19.4 / 10.8.2 | React and Expo |
| Expo | SDK 54 | React Native UI smoke test |
| Xcode | 27.3 / DeviceHub | iPhone 17 simulator |
| Android Emulator | Medium_Phone_API_36.1 | Android UI smoke test |
| Listener Python | Existing Python 3.9 environment at time of PoC | Slack and Calendar capture |
| MCP Python | Local Python 3.12 virtual environment | MCP and FastAPI |

| Service | Address |
|---|---|
| PostgreSQL | `localhost:5432` |
| Expo / Metro | `http://localhost:8082/status` |
| iOS Expo Go | `exp://127.0.0.1:8082` |
| Android Expo Go | `exp://10.0.2.2:8082` |
| MCP endpoint | `http://127.0.0.1:8001/mcp` |
| FastAPI gateway | `http://127.0.0.1:8002` |
| React chatbot | `http://127.0.0.1:5175` |

The test scripts use isolated ports and local dependencies so the existing MyDentistIsAvailableNow Expo environment is not modified.

## 5. Local secrets and environment variables

Keep the following exports in your local `~/.zshrc`. Replace placeholders with your own local credentials.

```bash
# OmVrti PoC: local development only
export SLACK_APP_TOKEN="YOUR_SLACK_APP_TOKEN"
export SLACK_BOT_TOKEN="YOUR_SLACK_BOT_TOKEN"
export PGPASSWORD="YOUR_LOCAL_POSTGRES_PASSWORD"
```

Then reload the shell:

```bash
source ~/.zshrc
```

Check whether variables exist **without printing their values**:

```bash
for key in SLACK_APP_TOKEN SLACK_BOT_TOKEN PGPASSWORD; do
  if printenv "$key" >/dev/null; then
    echo "$key is set"
  else
    echo "$key is missing"
  fi
done
```

The Slack listener uses the two Slack tokens. PostgreSQL clients use `PGPASSWORD`. The MCP launcher expects this variable and will not prompt for a password.

- The Google Calendar OAuth files must be kept next to the listener. Existing authorized tokens are reused, and the listener attempts OAuth refresh when necessary.
- Do not share live tokens, local database credentials, OAuth files or captured personal/enterprise data in source control or the demo.
- If credentials were ever posted in a chat, screenshot or source repository, rotate/revoke them.
- The local `~/.zshrc` approach is convenient for this demo only; production would use a secret manager, limited-scope credentials and user-based authorization.

Suggested local `.gitignore` entries (relative to this folder):

```gitignore
credentials.json
calendar-token.json
.omvrti-local.json
.env
.env.*
**/.venv/
**/node_modules/
**/logs/
**/.expo/
**/.expo-smoke-test/
**/.backup-*/
**/__pycache__/
*.log
.DS_Store
```

Ignore rules do not remove files already tracked in Git. Check tracked files before committing.

## 6. Connectors, setup and individual commands

### PostgreSQL and DBeaver

The database already exists on the Mac:

| Setting | Value |
|---|---|
| Host | localhost |
| Port | 5432 |
| Database | omvrti_mvp |
| Owner / application DB role | omvrti_app |
| Password | Local `PGPASSWORD` environment variable |

Check PostgreSQL, or start the installed Homebrew service if it is stopped:

```bash
brew services list
brew services start postgresql@17
psql --version
psql -h localhost -U omvrti_app -d omvrti_mvp
```

Only if configuring a **new** local database, use an existing PostgreSQL administrator:

```sql
-- Run in psql connected to the administrator database, only if not yet created:
CREATE ROLE omvrti_app WITH LOGIN;
\password omvrti_app
CREATE DATABASE omvrti_mvp OWNER omvrti_app;
```

Create the tables and seed sample data:

```bash
source ~/.zshrc
psql -h localhost -U omvrti_app -d omvrti_mvp \
  -v ON_ERROR_STOP=1 -f omvrti-setup.sql
```

This setup script is rerunnable without duplicating seeded records or resetting existing demo-user passwords. Running it after cleanup **repopulates sample records**.

DBeaver (already installed) can be launched using:

```bash
open -a DBeaver
```

For a new installation only:

```bash
brew install --cask dbeaver-community
```

In DBeaver connect using the database settings above. Open `omvrti_mvp → Schemas → public → Tables`. Double-click a table, select the **Data** tab, and refresh to see new rows.

### Slack — real messaging capture

- Existing test workspace: OpinionTrade.
- Test channel: `#signal-test`.
- Existing test Slack app: Signal Capture.
- The app uses a bot OAuth token and an app-level Socket Mode token. Its app-level token has `connections:write`; the bot must be authorized for the message event and relevant channel access. Invite the app to the test channel.
- Preserve the working Slack app configuration; don't create another app or reconfigure it for every demo. Rotate disclosed tokens as needed.
- Optional: set `SLACK_CHANNEL_ID` to the test channel ID to restrict listening to that channel.

If the listener's original Python environment is missing packages, install:

```bash
python3 -m pip install slack-bolt psycopg2-binary
```

Run:

```bash
source ~/.zshrc
python3 -u slack-to-postgres.py
```

Send a fresh test message in the channel. The terminal prompts:

```text
NEW SLACK SIGNAL CAPTURED
...
Send this record to PostgreSQL? [y/N]: y
SAVED — signals.id = ... | slack | demo1@example.com
```

This is a real Slack event, not a generated message. Slack event handling queues approvals without blocking reception.

### Google Calendar — real calendar capture

- Google Cloud project configured with Calendar API and desktop OAuth client.
- The signed-in account needs to be an approved test user if the OAuth app is in testing mode.
- OAuth is calendar read-only. The listener first establishes a baseline and then polls incremental changes.
- Keep the existing `credentials.json` and `calendar-token.json` locally.
- If the initial Google screen says access is blocked, confirm the Google OAuth project and test-user list. If the token can no longer refresh, reauthorize deliberately instead of repeatedly reinstalling packages.

If libraries are missing from the existing listener environment:

```bash
python3 -m pip install google-api-python-client google-auth \
  google-auth-httplib2 google-auth-oauthlib psycopg2-binary
```

Run:

```bash
source ~/.zshrc
python3 -u calendar-to-postgres.py --interval 5
```

Wait until the baseline is complete, then create/update a test event in Google Calendar. Enter `y` at the prompt to save it. This test uses approximately five-second polling, not a push webhook. Google may impose API quotas; production capture should use a suitable sync design.

### Mobile test — React Native / Expo

```bash
chmod +x expo-launch-test.sh
./expo-launch-test.sh
```

The launcher uses the existing SDK 54 Expo Go applications/cached artifacts, creates the dedicated smoke-test app when required, starts Metro on port 8082, and launches both simulators. It uses Xcode DeviceHub and explicit simulator commands instead of relying on Expo's iOS shortcut. Android is given a startup delay and retry sequence.

Check Metro:

```bash
curl http://127.0.0.1:8082/status
```

Expected: `packager-status:running`.

Android manual fallback (while Metro continues running):

```bash
adb devices -l
adb -s emulator-5554 reverse tcp:8082 tcp:8082
adb -s emulator-5554 shell am force-stop host.exp.exponent
sleep 2
adb -s emulator-5554 shell am start -W \
  -a android.intent.action.VIEW \
  -d "exp://10.0.2.2:8082" -p host.exp.exponent
```

Use the correct emulator serial if it changes. The configured AVD is `Medium_Phone_API_36.1`. On iOS the selected device is iPhone 17, identifier `4EAED634-D6D2-4463-BE9E-D1AA596A1AE0`.

The iOS manual link-opening fallback:

```bash
xcrun simctl list devices booted
xcrun simctl openurl booted "exp://127.0.0.1:8082"
```

Only use `booted` if one simulator is booted; the launcher normally targets the explicit device ID. The mobile screen validates form input only. It does not verify user credentials against PostgreSQL.

### MCP server and React web chatbot

```bash
source ~/.zshrc
chmod +x mcp-chat-test.sh
./mcp-chat-test.sh
```

The script generates the components, installs missing dependencies locally, verifies the database connection, tests MCP discovery and a query, starts the services, and opens the web browser. The chatbot's MCP URL is `http://127.0.0.1:8001/mcp`.

If Python dependency installation fails because the original Python is too old, install Python 3.12 alongside it:

```bash
brew install python@3.12
```

The MCP script checks for a compatible Python and uses/rebuilds its own `mcp-chat-test/.venv` as needed. Do not switch or uninstall the Python environment used by the already-working signal listeners.

Click **Connect** in the web UI and try:

| Chat input | Behavior |
|---|---|
| Show Slack messages | Recent Slack records |
| Show Slack to Bombay | Slack text search with query `bombay` |
| Show calendar events about Bombay | Calendar text search with query `Bombay` |
| Search for Bombay | Search both Slack and Calendar |
| Show all signals | Return recent records from both tools |

MCP tools:

```python
get_slack_messages(query="")
get_calendar_events(query="")
```

The optional query is a case-insensitive literal keyword/phrase filter over title, content and sender. An empty query returns up to 25 recent records per source. The gateway supports common question phrasing through rules. It does not use an LLM, semantic search, date reasoning or arbitrary generated SQL.

If no match exists, the UI responds conversationally, for example:

> I couldn't find any calendar events matching "Bombay".

Empty tool results are suppressed. If only one source has matches, only those nonempty records are displayed, along with a friendly message about the missing source.

## 7. Database design

Three tables (plain PostgreSQL; JSONB retains selected source metadata):

| Table | Purpose | Important fields |
|---|---|---|
| `users` | Application user records | id, email, display_name, password_hash, is_active |
| `connections` | One source entry per user/source | id, user_id, source, status, external_account_id, last_capture_at |
| `signals` | Unified captured information | id, connection_id, user_id, source, external_id, signal_type, title, content, sender, occurred_at, event_start_at, event_end_at, captured_at, raw_payload, is_sample |

- Foreign keys enforce the relationship between user, source and signal.
- Unique keys prevent duplicate records for the same connection and external ID.
- The application users' seeded passwords are salted bcrypt hashes in PostgreSQL (via pgcrypto).
- Captured real records have `is_sample = false`; SQL seed data is marked `true`.
- Initial seed: 5 users, 40 connection rows (8 sources per user), and 13 sample signals (7 Slack, 6 Calendar).
- The PoC writes/reads the fixed demo identity `demo1@example.com`. Other demo users are prepared for later authentication tests, not active multi-user functionality.
- A connection row does not prove a live OAuth authorization. The listeners use their existing local credentials; connection-management UI is not implemented.

### Public fictional demo-user credentials

These are non-production credentials for the seeded application users only, not the PostgreSQL service login. The mobile screen does not authenticate them yet.

| Application login | Demo password |
|---|---|
| demo1@example.com | DemoUser1! |
| demo2@example.com | DemoUser2! |
| demo3@example.com | DemoUser3! |
| demo4@example.com | DemoUser4! |
| demo5@example.com | DemoUser5! |

### Useful SQL checks

```sql
SELECT id, email, display_name, is_active FROM users ORDER BY id;

SELECT source, status, count(*) FROM connections
GROUP BY source, status ORDER BY source, status;

SELECT id, source, title, content, captured_at, is_sample
FROM signals ORDER BY captured_at DESC, id DESC;

SELECT id, source, title, content, captured_at
FROM signals
WHERE NOT is_sample AND user_id = (
    SELECT id FROM users WHERE email = 'demo1@example.com'
)
ORDER BY captured_at DESC;

SELECT id, source, title, content
FROM signals
WHERE source = 'slack' AND user_id = (
    SELECT id FROM users WHERE email = 'demo1@example.com'
)
AND (title ILIKE '%Bombay%' OR content ILIKE '%Bombay%');
```

### Reset demo data

```bash
source ~/.zshrc
./clean-OmVrtiDB.sh
```

The reset asks for approval. It permanently truncates all signal records, resets the signal IDs and clears connection status/capture timestamps. It preserves the database, schema, five demo accounts and source rows. Stop old listeners before cleaning; no physical database is dropped.

## 8. Troubleshooting and shutdown

| Symptom | What to check |
|---|---|
| Missing `SLACK_BOT_TOKEN` / `SLACK_APP_TOKEN` | Run `source ~/.zshrc` in the terminal launching Slack. |
| Missing `PGPASSWORD` | Source the Zsh exports; do not hardcode it into the script. |
| `No module named slack_bolt`, `google` or `psycopg2` | Install the dependency into the same Python used for the corresponding standalone listener. |
| MCP package installation fails | Check that the MCP project's dedicated Python is at least 3.10; 3.12 was used here. Do not disrupt the standalone listener environment. |
| Android launches home screen only | Keep Metro running, use the manual Android URL/force-stop/delay commands above. |
| Expo CLI can't find Simulator.app | Xcode 27 uses DeviceHub on this Mac; use the provided explicit simctl launcher. |
| React blank screen / `destroy is not a function` | Use the current MCP launcher. The React scrolling effect was corrected so it does not return a cleanup value. |
| MCP connection fails | Check `mcp-chat-test/logs/gateway.log` and `mcp-chat-test/logs/mcp.log`. |
| PostgreSQL check fails | Check `mcp-chat-test/logs/db-check.log`, database role, password and existing schema. |
| Search returns recent records instead of matches | Use the current parser; it supports `about`, `to`, and compact source queries. The content filter is literal. |
| No database rows | Ensure the correct demo user/source, and enter `y` at the listener prompt. Refresh DBeaver. |
| "Port already in use" | Stop the earlier demo service; the launchers deliberately refuse to kill unrelated processes. |

Inspect only relevant processes instead of the complete Mac process list:

```bash
ps -ef | grep -E 'expo-launch-test|slack-to-postgres|calendar-to-postgres|mcp-chat-test|uvicorn|server.py|vite' | grep -v grep

lsof -nP -iTCP -sTCP:LISTEN | grep -E ':5432|:8082|:8001|:8002|:5175'
```

Stop each service using Ctrl+C in its own terminal. If needed, identify and verify the current PIDs before sending a targeted TERM signal. Do not use `killall node` or `killall Python`, as this could stop other projects. Metro's JavaScript workers are normal children of the Metro process.

Optionally, close the selected simulators only:

```bash
adb devices -l
# Verify the serial and AVD before stopping.
adb -s emulator-5554 emu avd name
adb -s emulator-5554 emu kill
xcrun simctl shutdown 4EAED634-D6D2-4463-BE9E-D1AA596A1AE0
```

Do not stop or drop PostgreSQL merely to end a demo.

## 9. Proven scope and remaining MVP work

The challenge asks for mobile registration/login, connection management and near-real-time authorized capture for eight information signals, plus access within Glean and Microsoft Teams, a reusable architecture, source code, database design and a demonstration.

| Source | PoC status |
|---|---|
| Slack (messaging) | Live capture and PostgreSQL storage demonstrated |
| Microsoft Teams (messaging) | Not implemented |
| Outlook Mail | Not implemented |
| Apple Mail | Not implemented |
| Apple Siri / voice | Not implemented |
| Google Android / voice | Not implemented |
| Google Calendar | Live capture and approved PostgreSQL storage demonstrated in local demo |
| Outlook Calendar | Not implemented |

Additional implemented/tested foundations: local PostgreSQL schema and seed, iOS and Android login UI smoke test, React web chatbot, real MCP discovery and calls, query filtering and no-results formatting, guided multi-terminal startup.

**Remaining MVP scope:**

1. Implement actual mobile registration and login against the users table; issue secure sessions/tokens and isolate each user's data.
2. Add per-user source consent, OAuth connection/disconnection and accurate status.
3. Move from manual insertion approval to automatic capture **after authorization**, with retries, deduplication, reliable sync cursors and error reporting.
4. Evaluate API availability, enterprise permissions and privacy constraints for the remaining six signals. In particular, device-side voice/mail capture must be qualified; not every named platform exposes unrestricted event APIs.
5. Implement authorized enterprise access via Glean and Microsoft Teams. A local MCP server alone does not establish those integrations.
6. Externalize configuration securely, add authentication and authorization to MCP/API, restrict database roles, and verify behavior for up to 100 users.
7. Add an LLM only if open-ended language understanding or summarization is necessary. No vector database is required for the demonstrated structured retrieval.

For production: deployment, managed secrets, access control, observability, tests, backups, retention/deletion policy and scaling. Do not claim that the PoC has tested 100-user concurrency, enterprise integration or full automatic ingestion.

## 10. Why these technology choices

| Technology | Rationale | Alternatives considered |
|---|---|---|
| PostgreSQL | Relational ownership, integrity constraints, SQL queries, flexible JSONB metadata | SQLite for a single-user local demo; document DB for flexible records; neither required here |
| Python | Quick independently tested integration listeners and MCP service | Node.js implementation possible; Python matches existing integrations |
| FastAPI | Small REST gateway and clean client/server boundary | Direct browser MCP client or consolidated server; gateway avoids exposing DB credentials |
| MCP | Standard tool discovery and invocation; reusable integration boundary | REST-only access is a valid simpler option for mobile; MCP helps demonstrate reusable AI/enterprise access |
| React and Vite | Lightweight web playground, rapid development | Plain HTML or other frontend framework |
| Expo / React Native | Shared cross-platform UI code | Native Swift/Kotlin or Flutter |
| local scripts | Repeatable guided proof-of-concept recording | Docker Compose or managed cloud deployment can follow once the architecture is integrated |

AI-assisted workflow: ChatGPT generated and iterated on scripts, SQL and debugging approaches. The human operator verified real system behavior on macOS, including the Android Metro URL fix, Python environment compatibility, Slack capture, PostgreSQL/MCP retrieval, query parsing, and React no-results behavior. Syntax validation and targeted parser/formatting tests were performed during iteration; this is not yet a full automated end-to-end QA suite.

**Demo narrative:** Send a real authorized message/event → preview it → approve storage → inspect PostgreSQL → ask the chatbot to retrieve it through MCP. Show the mobile UI separately. This proves foundational technical feasibility with honest boundaries.
