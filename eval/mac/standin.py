"""A model that is none: standin.py <port> <file>. Answers every chat request at once with "Fine." and writes down the text it was sent.
On port 1234 the installed app takes it for LM Studio, so what the app sends can be looked at without a model and without a key."""
import http.server, json, sys, time


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        said, pictures = [], 0
        for m in body["messages"][1:]:
            for part in m["content"] if isinstance(m["content"], list) else [{"type": "text", "text": m["content"] or ""}]:
                if part["type"] == "text": said.append(part["text"])
                else: pictures += 1
        with open(sys.argv[2], "a") as f: f.write(json.dumps({"at": time.time(), "text": "\n".join(said), "pictures": pictures}) + "\n")
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.end_headers()
        for delta, end in (({"role": "assistant", "content": "Fine."}, None), ({}, "stop")):
            self.wfile.write(("data: " + json.dumps({"id": "x", "object": "chat.completion.chunk", "model": body["model"], "choices": [{"index": 0, "delta": delta, "finish_reason": end}]}) + "\n\n").encode())
        self.wfile.write(b"data: [DONE]\n\n")

    def do_GET(self): self.send_response(200); self.send_header("Content-Length", "0"); self.end_headers()
    do_HEAD = do_GET
    def log_message(self, *_): pass


http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
