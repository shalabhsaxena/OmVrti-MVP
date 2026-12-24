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
