"""A pretended model that knows the answers, to prove the whole chain without a real one: requests, tool calls, several steps in a turn.
fake.py <steps.json> <port>. Use it as MODEL=lmstudio:fake with port 1234."""
import http.server, json, re, sys
steps, at = json.load(open(sys.argv[1])), 0

def reply(screen):
    """All the steps that can be done on this screen, up to the first that changes it as a whole."""
    global at
    calls, listed = [], {}
    for id, label in re.findall(r'^\s*(e\d+) \w+ "([^"]*)"', screen, re.M): listed.setdefault(label, id)
    while at < len(steps):
        kind, label, *text = steps[at]
        if kind == "scroll":
            if label not in listed: return calls + [("scroll_element", {"id": listed["Where you earned it"], "direction": "down"})]
        elif label not in listed: return calls or [("look", {})]
        else: calls.append(("click_element", {"id": listed[label]}) if kind == "click" else ("set_value", {"id": listed[label], "text": text[0]}))
        at += 1
        if label == "Application": break
    return calls or [("finish", {"summary": "The draft is saved."})]

class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        said = [c if isinstance(c, str) else "\n".join(p.get("text", "") for p in c) for c in (m.get("content") or "" for m in body["messages"])]
        text = [t for t in said if "<screen>" in t][-1:] or [""]
        print(len(body["messages"]), "messages,", sum("image_url" in p for m in body["messages"] if isinstance(m["content"], list) for p in m["content"]), "pictures", flush=True)
        calls = reply(text[0])
        print("   ", calls, flush=True)
        delta = {"role": "assistant", "tool_calls": [{"index": i, "id": f"c{i}", "type": "function", "function": {"name": n, "arguments": json.dumps(a)}} for i, (n, a) in enumerate(calls)]}
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.end_headers()
        for choice, usage in (({"index": 0, "delta": delta, "finish_reason": None}, None), ({"index": 0, "delta": {}, "finish_reason": "tool_calls"}, {"prompt_tokens": 1, "completion_tokens": 1})):
            self.wfile.write(b"data: " + json.dumps({"choices": [choice], **({"usage": usage} if usage else {})}).encode() + b"\n\n")
        self.wfile.write(b"data: [DONE]\n\n")
    def log_message(self, *_): pass
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), Handler).serve_forever()
