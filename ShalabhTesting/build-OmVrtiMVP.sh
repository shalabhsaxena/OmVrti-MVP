#!/usr/bin/env bash
# Guided local demonstration launcher for macOS Terminal.
# Run from ShalabhTesting. Does not install or modify your global tools.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

banner() {
  printf '\n============================================================\n'
  printf '  %s\n' "$1"
  printf '============================================================\n'
}

ask() {
  local prompt="$1" answer
  while true; do
    if ! read -r -p "$prompt [y/N]: " answer; then return 1; fi
    case "$answer" in
      y|Y|yes|YES|Yes) return 0 ;;
      n|N|no|NO|No|'') return 1 ;;
      *) echo "Please enter y or n." ;;
    esac
  done
}

continue_when_ready() {
  local prompt="$1" answer
  echo "$prompt"
  if ! read -r -p "Press Enter when ready, or type q to stop the launcher: " answer; then exit 0; fi
  case "$answer" in q|Q|quit|QUIT) echo "Launcher stopped. Opened services are left running."; exit 0;; esac
}

# Open a NEW Terminal window. The command contains no credential values.
launch_terminal() {
  local label="$1" command="$2" quoted_root shell_command
  printf -v quoted_root '%q' "$ROOT"
  # Each new Terminal starts in the same project directory and uses ~/.zshrc.
  shell_command="source ~/.zshrc; cd -- $quoted_root && $command"
  echo "Opening $label in a new Terminal window..."
  osascript - "$shell_command" <<'APPLESCRIPT'
on run argv
    set commandText to item 1 of argv
    tell application "Terminal"
        activate
        do script commandText
    end tell
end run
APPLESCRIPT
}

banner "OMVRTI MVP — ONE-SHOT GUIDED DEMO"
echo "Project: $ROOT"
echo "Keep this launcher terminal open. Other services get their own windows."
echo "Stop any earlier demo listeners and Metro/MCP servers before proceeding."

for file in expo-launch-test.sh slack-to-postgres.py calendar-to-postgres.py mcp-chat-test.sh clean-OmVrtiDB.sh; do
  [[ -f "$ROOT/$file" ]] || { echo "Missing $file in $ROOT"; exit 1; }
done
for command in osascript python3 psql lsof; do
  command -v "$command" >/dev/null || { echo "Missing command: $command"; exit 1; }
done
for key in SLACK_APP_TOKEN SLACK_BOT_TOKEN PGPASSWORD; do
  if [[ -z "${!key:-}" ]]; then
    echo "Missing environment variable $key. Run source ~/.zshrc and restart this launcher."
    exit 1
  fi
done
if ! python3 -c 'import slack_bolt, psycopg2, google.auth, googleapiclient.discovery, google_auth_oauthlib' >/dev/null 2>&1; then
  echo "Python listener dependencies are missing from your current python3."
  echo "Install them with:"
  echo "python3 -m pip install slack-bolt psycopg2-binary google-api-python-client google-auth google-auth-httplib2 google-auth-oauthlib"
  exit 1
fi
if [[ ! -f "$ROOT/credentials.json" && ! -f "$ROOT/calendar-token.json" ]]; then
  echo "Missing Google Calendar credentials.json and calendar-token.json."
  exit 1
fi
# Refuse to disturb older servers rather than silently killing processes.
for port in 8082 8001 8002 5175; do
  if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "Port $port already has a server. Stop the previous Expo/MCP test and rerun."
    exit 1
  fi
done

banner "STEP 0 — POSTGRESQL"
echo "Target database: omvrti_mvp"
echo "Cleaning removes all captured and sample signals, including previously approved records."
echo "The database, five demo accounts and source rows will remain."
if ask "Clean the PostgreSQL database before this demo?"; then
  bash "$ROOT/clean-OmVrtiDB.sh" --confirmed
else
  echo "Keeping existing PostgreSQL data."
fi

banner "STEP 1 — iOS AND ANDROID APPLICATIONS"
if ask "Launch the mobile app on iOS and Android now?"; then
  launch_terminal "Expo mobile app" "bash ./expo-launch-test.sh"
  continue_when_ready "Wait until both OmVrti MVP login screens appear. Metro must stay running."
else
  echo "Mobile launch skipped."
fi

banner "STEP 2 — SLACK LISTENER"
if ask "Launch the Slack listener now?"; then
  launch_terminal "Slack listener" "python3 -u slack-to-postgres.py"
  continue_when_ready "Send a message to #signal-test. Enter y in the Slack terminal to save it to PostgreSQL."
else
  echo "Slack launch skipped."
fi

banner "STEP 3 — GOOGLE CALENDAR LISTENER"
if ask "Launch the Google Calendar listener now?"; then
  launch_terminal "Google Calendar listener" "python3 -u calendar-to-postgres.py --interval 5"
  continue_when_ready "Wait for the Calendar listener's baseline to complete. Create a new calendar event, then enter y in its terminal to save it."
else
  echo "Calendar launch skipped."
fi

banner "STEP 4 — DBeaver (OPTIONAL)"
if ask "Open DBeaver to inspect the inserted records?"; then
  open -a DBeaver || echo "Could not open DBeaver; launch it manually."
  continue_when_ready "Refresh public.signals in DBeaver and verify the live records."
else
  echo "DBeaver launch skipped."
fi

banner "STEP 5 — REACT CHATBOT AND MCP SERVER"
if ask "Launch the chatbot and MCP server now?"; then
  launch_terminal "MCP chatbot" "bash ./mcp-chat-test.sh"
  continue_when_ready "Wait for the browser to open, click Connect, and search your newly captured data."
else
  echo "Chatbot launch skipped."
fi

banner "DEMO LAUNCHER COMPLETE"
echo "All selected services are left running in their own terminals."
echo "React chat: http://127.0.0.1:5175"
echo "MCP server: http://127.0.0.1:8001/mcp"
echo "PostgreSQL: localhost:5432 / omvrti_mvp"
echo "To stop a service, press Ctrl+C in its own terminal."
echo "Mobile login is a UI smoke test; listeners still use manual approval."
