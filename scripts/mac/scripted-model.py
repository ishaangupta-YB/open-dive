import json,re,time
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from pathlib import Path
OD=Path.home()/'od'
LONG=open(OD/'long.md').read()
class H(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*a): pass
    def do_GET(self):
        b=json.dumps({"data":[{"id":"scripted"}]}).encode(); self.send_response(200); self.send_header('content-type','application/json'); self.send_header('content-length',str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        d=json.loads(self.rfile.read(int(self.headers['content-length']))); ms=d['messages']
        def text(m): c=m.get('content'); return c if isinstance(c,str) else ' '.join(p.get('text','') for p in c or [])
        users=[text(m) for m in ms if m['role']=='user']; ask=next((re.search(r'User: (.*)',u).group(1) for u in users if 'User: ' in u),''); last=' '.join(text(m) for m in ms); turns=sum(m['role']=='assistant' for m in ms)
        open(OD/'fake.log','a').write(json.dumps({"ask":ask,"turns":turns,"tools":[text(m) for m in ms if m['role']=='tool'][-3:],"notes":re.findall(r"note: .*",last),"images":sum(isinstance(m.get('content'),list) and any(p['type']!='text' for p in m['content']) for m in ms)})+"\n")
        self.send_response(200); self.send_header('content-type','text/event-stream'); self.send_header('connection','close'); self.end_headers()
        def out(delta,finish=None): self.wfile.write(b'data: '+json.dumps({"id":"x","choices":[{"index":0,"delta":delta,"finish_reason":finish}]}).encode()+b'\n\n'); self.wfile.flush()
        def tool(name,args,i=0): out({"tool_calls":[{"index":i,"id":f"c{turns}{i}","type":"function","function":{"name":name,"arguments":json.dumps(args)}}]})
        time.sleep(0.6)
        if 'calculator' in ask.lower():
            def find(n):
                m=re.findall(r'(e\d+) Button "%s"'%re.escape(n),last); return m and m[-1]
            keys=[["2","4","9"],["Multiply","0"],["Point"],["1","8"],["Equals"]]
            if turns==0: out({"content":"I open the calculator."}); tool("open_app",{"name":"Calculator"})
            elif turns<=len(keys):
                out({"content":f"Now part {turns} of the sum."})
                for i,k in enumerate(keys[turns-1]):
                    e=find(k) or find(k.lower()); tool("click_element",{"id":e or "e0"},i)
            else: out({"content":"The result is **44.82**."})
            out({},"tool_calls" if turns<=len(keys) else "stop")
        else:
            for w in re.findall(r'\S+\s*',LONG): out({"content":w}); time.sleep(0.02)
            out({},"stop")
        self.wfile.write(b'data: [DONE]\n\n'); self.wfile.flush(); self.close_connection=True
ThreadingHTTPServer(('127.0.0.1',1234),H).serve_forever()
