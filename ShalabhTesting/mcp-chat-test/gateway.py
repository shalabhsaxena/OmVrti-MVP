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
