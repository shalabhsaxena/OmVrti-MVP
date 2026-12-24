#!/usr/bin/env bash
# Local PostgreSQL-backed MCP smoke test. No API key or global installs.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$ROOT/mcp-chat-test"
mkdir -p "$APP"
cd "$APP"
for c in python3 node npm curl lsof; do
  command -v "$c" >/dev/null || { echo "Missing $c"; exit 1; }
done
for port in 8001 8002 5175; do
  if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "Port $port is already in use. Stop that test first; no process was killed."
    exit 1
  fi
done

# Update the dedicated test source files, retaining backups.
BACKUP="$APP/.backup-$(date +%Y%m%d-%H%M%S)-$$"
mkdir -p "$BACKUP"
for file in server.py gateway.py src.jsx; do
  if [[ -f "$file" ]]; then cp -p "$file" "$BACKUP/$file"; fi
done
cat > server.py <<'PY'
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
PY

cat > gateway.py <<'PY'
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from mcp import ClientSession
from mcp.client.streamable_http import streamablehttp_client
import json
import logging
import re
logger = logging.getLogger("uvicorn.error")

app = FastAPI(title="OmVrti MCP Demo Gateway")

class Connection(BaseModel):
    url: str

class Chat(Connection):
    message: str

def check_url(url):
    # Local-only demo: never proxy arbitrary URLs from the browser.
    if url not in ("http://localhost:8001/mcp", "http://127.0.0.1:8001/mcp"):
        raise HTTPException(400, "For this smoke test, use http://127.0.0.1:8001/mcp.")
    return "http://127.0.0.1:8001/mcp"

def extract(result):
    if result.isError:
        raise RuntimeError("MCP tool returned an error")
    structured = getattr(result, "structuredContent", None)
    if structured is not None:
        return structured.get("result", structured) if isinstance(structured, dict) else structured
    values = []
    for item in result.content:
        if item.type == "text":
            try:
                value = json.loads(item.text)
            except ValueError:
                value = item.text
            values.extend(value if isinstance(value, list) else [value])
    return values

@app.get("/health")
def health():
    return {"ok": True}

@app.post("/api/connect")
async def connect(data: Connection):
    url = check_url(data.url)
    try:
        async with streamablehttp_client(url) as (read, write, _):
            async with ClientSession(read, write) as session:
                await session.initialize()
                result = await session.list_tools()
                return {"tools": [{"name": str(t.name), "description": str(t.description or "")} for t in result.tools]}
    except Exception:
        logger.exception("MCP connection failed")
        raise HTTPException(502, "Unable to initialize MCP. See logs/gateway.log and logs/mcp.log.")

def parse_request(text):
    text = text.strip()
    # Recognize common ways of expressing a literal content search.
    parts = re.split(r"\b(?:about|containing|matching|regarding|related to|that contain|that mention|for|to|with)\s+",
                     text, maxsplit=1, flags=re.IGNORECASE)
    command = parts[0].lower()
    query = parts[1].strip().rstrip("?.!").strip().strip(chr(34) + chr(39))[:200] if len(parts) == 2 else ""
    slack = bool(re.search(r"\b(?:slack|messages?|chats?)\b", command))
    calendar = bool(re.search(r"\b(?:calendar|meetings?|events?|schedule|appointments?)\b", command))
    both = bool(re.search(r"\b(?:all signals|both|all sources|all records)\b", command))
    if both or (not slack and not calendar and query and re.search(r"\b(?:search|find|show)\b", command)):
        slack = calendar = True
    wanted = (["get_slack_messages"] if slack else []) + (["get_calendar_events"] if calendar else [])
    # Also handle compact phrasing such as "show Slack Bombay".
    if not query and len(parts) == 1 and len(wanted) == 1:
        prefix = r"^(?:(?:show|list|get|find|search|display|retrieve)\s+)?(?:(?:me|my|the|all|recent|latest|upcoming)\s+)*(?:slack(?:\s+messages?)?|messages?|chats?|google\s+calendar(?:\s+events?)?|calendar(?:\s+events?)?|meetings?|events?|schedule|appointments?)\b"
        tail = re.sub(prefix, "", text, count=1, flags=re.IGNORECASE).strip()
        if tail != text and tail:
            query = tail.rstrip("?.!").strip()[:200]
    return wanted, query

def format_results(calls, query):
    """Present empty results conversationally and omit empty tool traces."""
    labels = {
        "get_slack_messages": ("Slack message", "Slack messages"),
        "get_calendar_events": ("calendar event", "calendar events"),
    }

    def record_count(data):
        if isinstance(data, list):
            return len(data)
        return 1 if data else 0

    def join_words(items):
        return " or ".join(items)

    found, missing, summaries = [], [], []
    for call in calls:
        singular, plural = labels.get(call["name"], ("record", "records"))
        count = record_count(call["data"])
        if count:
            found.append(call)
            summaries.append(f"{count} {singular if count == 1 else plural}")
        else:
            missing.append(plural)

    suffix = f' matching "{query}"' if query else " in your captured data"
    if not found:
        items = join_words(missing) if missing else "records"
        return {"answer": f"I couldn't find any {items}{suffix}.", "calls": []}
    answer = "I found " + " and ".join(summaries) + suffix + "."
    if missing:
        answer += f" I couldn't find any {join_words(missing)}{suffix}."
    return {"answer": answer, "calls": found}

@app.post("/api/chat")
async def chat(data: Chat):
    url = check_url(data.url)
    wanted, query = parse_request(data.message)
    if not wanted:
        return {"answer": "Try: Show Slack messages about Bombay, show calendar events about travel, or search for Bombay.", "calls": []}
    try:
        async with streamablehttp_client(url) as (read, write, _):
            async with ClientSession(read, write) as session:
                await session.initialize()
                calls = []
                for name in wanted:
                    result = await session.call_tool(name, {"query": query})
                    calls.append({"name": name, "query": query, "data": extract(result)})
                return format_results(calls, query)
    except Exception:
        logger.exception("MCP tool call failed")
        raise HTTPException(502, "MCP query failed. See logs/gateway.log and logs/mcp.log.")
PY

if [[ ! -f package.json ]]; then
cat > package.json <<'JSON'
{"name":"omvrti-mcp-chat-test","private":true,"type":"module","scripts":{"dev":"vite"},"dependencies":{"react":"18.3.1","react-dom":"18.3.1","vite":"^6.4.0"}}
JSON
fi
if [[ ! -f vite.config.js ]]; then
cat > vite.config.js <<'JS'
import { defineConfig } from 'vite';
export default defineConfig({server:{host:'127.0.0.1', port:5175, strictPort:true,
  proxy:{'/api':'http://127.0.0.1:8002'}}});
JS
fi
if [[ ! -f index.html ]]; then
cat > index.html <<'HTML'
<!DOCTYPE html><html lang="en"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>OmVrti MCP Playground</title></head><body><div id="root"></div><script type="module" src="/src.jsx"></script></body></html>
HTML
fi
cat > src.jsx <<'JSX'
import React, {useState, useRef, useEffect} from 'react';
import {createRoot} from 'react-dom/client';
import './style.css';
const DEFAULT='http://127.0.0.1:8001/mcp';
function App(){
  const [url,setUrl]=useState(DEFAULT),[tools,setTools]=useState([]),[connected,setConnected]=useState(false);
  const [input,setInput]=useState(''),[messages,setMessages]=useState([]),[busy,setBusy]=useState(false),[error,setError]=useState('');
  const bottom=useRef(null);
  useEffect(()=>{
    // Do not return scrollIntoView's result to React as an effect cleanup.
    bottom.current?.scrollIntoView({behavior:'smooth'});
  },[messages,busy]);
  async function post(path,body){
    const r=await fetch(path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
    const raw=await r.text();
    let data;try{data=JSON.parse(raw)}catch{throw new Error('Gateway returned an invalid response (HTTP '+r.status+'). Check logs/gateway.log.')}
    if(!r.ok)throw new Error(typeof data?.detail==='string'?data.detail:'Gateway request failed (HTTP '+r.status+').');
    if(!data||typeof data!=='object')throw new Error('Gateway response is empty.');
    return data;
  }
  async function connect(){
    setBusy(true);setError('');setConnected(false);setTools([]);
    try{const r=await post('/api/connect',{url});if(!Array.isArray(r.tools))throw new Error('No valid tool list returned.');setTools(r.tools.filter(t=>t&&typeof t.name==='string'));setConnected(true)}
    catch(e){setError(e.message)}finally{setBusy(false)}
  }
  async function send(text=input){
    if(!connected||busy||!text.trim())return;
    setInput('');setError('');setBusy(true);
    setMessages(m=>[...m,{role:'user',answer:text.trim()}]);
    try{const r=await post('/api/chat',{url,message:text.trim()});setMessages(m=>[...m,{role:'assistant',answer:typeof r.answer==='string'?r.answer:'MCP response',calls:Array.isArray(r.calls)?r.calls.filter(c=>c&&typeof c.name==='string'):[]}])}
    catch(e){setMessages(m=>[...m,{role:'assistant',answer:'Error: '+e.message}])}finally{setBusy(false)}
  }
  return <main>
    <header><div><div className="brand">OmVrti MVP</div><h1>MCP Playground</h1></div><span className="tag">Local test</span></header>
    <section className="connection">
      <label htmlFor="url">MCP server URL</label>
      <div className="line"><input id="url" value={url} disabled={busy} onChange={e=>{setUrl(e.target.value);setConnected(false);setTools([])}}/><button disabled={busy} onClick={connected?()=>{setConnected(false);setTools([])}:connect}>{connected?'Disconnect':'Connect'}</button></div>
      <div className={'status '+(connected?'ok':'')}>{connected?'● Connected — '+tools.length+' tools discovered':'○ Not connected'}</div>
      {!!error&&<p role="alert" className="error">{error}</p>}
      {!!tools.length&&<div className="tools">{tools.map(t=><code key={t.name} title={typeof t.description==='string'?t.description:''}>{t.name}</code>)}</div>}
    </section>
    <section className="chat">
      <div className="messages" aria-live="polite">
        {!messages.length&&<div className="welcome"><h2>Ask about your signals</h2><p>Connect to the MCP server to retrieve PostgreSQL Slack and calendar records for demo1@example.com.</p></div>}
        {messages.map((m,i)=><article className={'bubble '+m.role} key={i}><small>{m.role==='user'?'You':'MCP result'}</small><div>{m.answer}</div>{m.calls?.map(c=><div className="result" key={c.name}><code>{c.name}({JSON.stringify({query:c.query || ""})})</code><pre>{JSON.stringify(c.data,null,2)}</pre></div>)}</article>)}
        {busy&&connected&&<p className="muted">Working…</p>}<div ref={bottom}/>
      </div>
      <div className="suggestions">{['Show Slack messages','Show my meetings','Show all signals','Search for Bombay'].map(s=><button key={s} disabled={!connected||busy} onClick={()=>send(s)}>{s}</button>)}</div>
      <form className="composer" onSubmit={e=>{e.preventDefault();send()}}><input aria-label="Message" placeholder="Show Slack messages about Seattle…" value={input} onChange={e=>setInput(e.target.value)} disabled={!connected||busy}/><button disabled={!connected||busy||!input.trim()}>Send</button></form>
    </section>
    <footer>Real MCP protocol · PostgreSQL · Fixed demo user · Keyword routing, no LLM yet</footer>
  </main>;
}
class ErrorBoundary extends React.Component {
  constructor(props){super(props);this.state={failed:false}}
  static getDerivedStateFromError(){return {failed:true}}
  componentDidCatch(error,info){console.error('React render error',error,info)}
  render(){return this.state.failed?<main><h1>Unable to render MCP Playground</h1><p>Reload the page. If the problem persists, check the browser developer console.</p><button onClick={()=>window.location.reload()}>Reload</button></main>:this.props.children}
}
createRoot(document.getElementById('root')).render(<ErrorBoundary><App/></ErrorBoundary>);
JSX
if [[ ! -f style.css ]]; then
cat > style.css <<'CSS'
*{box-sizing:border-box}body{margin:0;background:#eef3f4;color:#183439;font:15px system-ui,sans-serif}main{max-width:850px;margin:32px auto;padding:0 20px}header{display:flex;justify-content:space-between;align-items:center;margin-bottom:20px}h1{font-size:28px;letter-spacing:-.8px;margin:4px 0}h2{font-size:20px}.brand{color:#17695d;font-weight:800}.tag,.tools code{background:#e5efec;padding:6px 10px;border-radius:8px;color:#185e51;font-size:12px}.connection,.chat{background:white;border:1px solid #dce5e5;border-radius:16px;padding:20px;margin-bottom:16px}label{display:block;font-weight:600;margin-bottom:8px}.line,.composer{display:flex;gap:8px}input{min-width:0;flex:1;border:1px solid #b7c9cb;border-radius:9px;padding:12px;font:inherit;color:inherit}button{background:#17695d;color:white;border:0;border-radius:9px;padding:12px 16px;font:inherit;font-weight:600;cursor:pointer}button:disabled{opacity:.45;cursor:not-allowed}.status{margin-top:12px;color:#63777a;font-size:13px}.ok{color:#17695d}.tools,.suggestions{display:flex;gap:8px;flex-wrap:wrap;margin-top:12px}.messages{min-height:320px;max-height:52vh;overflow:auto;padding:4px;display:flex;flex-direction:column;gap:14px}.welcome{text-align:center;color:#607578;margin:auto}.bubble{padding:13px 15px;border-radius:14px;max-width:90%;white-space:pre-wrap}.bubble small{display:block;color:#63777a;margin-bottom:6px;font-weight:bold}.bubble.user{align-self:flex-end;background:#dceee7}.bubble.assistant{align-self:flex-start;background:#f2f5f5}.result{margin-top:12px}.result pre{white-space:pre-wrap;overflow-wrap:anywhere;font-size:12px}.suggestions button{background:#e8f0ef;color:#17695d;font-size:12px;padding:8px 10px}.composer{margin-top:14px}.error{color:#a42b36}.muted,footer{color:#607578;font-size:12px}footer{text-align:center}@media(max-width:500px){main{padding:0 12px;margin:16px auto}.connection,.chat{padding:12px}.bubble{max-width:100%}}
CSS
fi

if [[ ! -x .venv/bin/python ]] || ! .venv/bin/python -c 'import sys; assert sys.version_info >= (3,10)' >/dev/null 2>&1; then
  PYTHON="$(command -v python3.12 || true)"
  if [[ -z "$PYTHON" ]] && command -v brew >/dev/null; then
    candidate="$(brew --prefix python@3.12 2>/dev/null || true)/bin/python3.12"
    if [[ -x "$candidate" ]]; then PYTHON="$candidate"; fi
  fi
  if [[ -z "$PYTHON" ]]; then PYTHON="$(command -v python3)"; fi
  "$PYTHON" -c 'import sys; assert sys.version_info >= (3,10), "Python 3.10+ required"' || { echo "Install Python 3.12 with brew install python@3.12."; exit 1; }
  if [[ -d .venv ]]; then mv .venv "$BACKUP/venv"; fi
  "$PYTHON" -m venv .venv
fi
if ! .venv/bin/python -c 'import mcp, fastapi, uvicorn, psycopg; from mcp.client.streamable_http import streamablehttp_client' >/dev/null 2>&1; then
  .venv/bin/python -m pip install 'mcp>=1.12,<2' 'fastapi>=0.115,<1' 'uvicorn>=0.30,<1' 'psycopg[binary]>=3.2,<4'
fi
if [[ ! -x node_modules/.bin/vite ]]; then npm install --no-audit --no-fund; fi
mkdir -p logs
# Read only the existing environment; never prompt or write a password file.
DB_PASSWORD="${PGPASSWORD:-}"
if [[ -z "$DB_PASSWORD" ]]; then
  echo "PGPASSWORD is not set. Run: source ~/.zshrc"
  exit 1
fi
echo "Checking PostgreSQL before starting the MCP server..."
PGPASSWORD="$DB_PASSWORD" .venv/bin/python server.py --check > logs/db-check.log 2>&1 || {
  echo "Database connection or schema check failed. See $APP/logs/db-check.log."
  echo "Verify the password and that omvrti-setup.sql has been executed."
  exit 1
}
cat logs/db-check.log
PIDS=()
cleanup(){ for pid in "${PIDS[@]}"; do kill "$pid" 2>/dev/null || true; done; }
trap cleanup EXIT
trap 'exit 130' INT TERM
PGPASSWORD="$DB_PASSWORD" .venv/bin/python server.py > logs/mcp.log 2>&1 & PIDS+=("$!")
unset DB_PASSWORD PGPASSWORD
.venv/bin/python -m uvicorn gateway:app --host 127.0.0.1 --port 8002 > logs/gateway.log 2>&1 & PIDS+=("$!")
node node_modules/vite/bin/vite.js > logs/ui.log 2>&1 & PIDS+=("$!")
READY=0
for ((i=0;i<45;i++)); do
  if curl -fsS --max-time 3 http://127.0.0.1:5175/ >/dev/null 2>&1 &&
     curl -fsS --max-time 3 -H 'Content-Type: application/json' -d '{"url":"http://127.0.0.1:8001/mcp"}' http://127.0.0.1:5175/api/connect >/dev/null 2>&1 &&
     curl -fsS --max-time 15 -H 'Content-Type: application/json' -d '{"url":"http://127.0.0.1:8001/mcp","message":"Show all signals"}' http://127.0.0.1:5175/api/chat >/dev/null 2>&1; then READY=1; break; fi
  sleep 2
done
if [[ "$READY" != 1 ]]; then echo "Startup failed. Logs:"; tail -30 logs/*.log; exit 1; fi
echo "React UI: http://127.0.0.1:5175"
echo "MCP server: http://127.0.0.1:8001/mcp"
echo "Gateway: http://127.0.0.1:8002"
echo "Click Connect and try Show all signals. Ctrl+C stops all three test services."
if command -v open >/dev/null; then open "http://127.0.0.1:5175/?v=6" || true; fi
wait
