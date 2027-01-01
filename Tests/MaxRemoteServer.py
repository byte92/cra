"""Loopback Chat Completions recorder for MaxRemoteHarness. Synthetic inputs only."""

from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import subprocess
import sys
import threading


class Model(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        try:
            self.respond()
        except Exception as error:
            self.server.errors.append(str(error) or type(error).__name__)
            self.send_error(400)

    def respond(self):
        assert self.path == "/v1/chat/completions", "unexpected endpoint"
        assert self.headers.get("Authorization") == "Bearer test-only", "missing test credential"
        assert not self.headers.get("Cookie"), "cookie sent"
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert body["model"] == "fixture"
        assert [m["role"] for m in body["messages"]] == ["system", "user"]
        assert "hidden-" not in json.dumps(body), "private URL or search data sent"
        prompt = body["messages"][-1]["content"]
        calls = self.server.calls
        if "Here are my tabs" in prompt:
            calls.append("tabs")
            assert not body["stream"] and "Project tab" in prompt
            result = {"assignments": [{"tab": i, "group": "Research" if i < 3 else "Projects"} for i in range(6)]}
        elif "Swift structured concurrency" in prompt:
            calls.append("title")
            assert not body["stream"]
            if calls.count("title") == 1:
                self.reply(400, "application/json", '{"error":{"code":"context_length_exceeded"}}')
                return
            result = {"filtered": "Swift Concurrency", "rewritten": "Concurrency"}
        elif "When does it open?" in prompt:
            calls.append("ask")
            assert body["stream"] and "The observatory opens at 09:30." in prompt
            result = {"excerpts": ["The observatory opens at 09:30."], "answer": "It opens at 09:30.", "keyAnswer": "09:30"}
        elif "Which opens earlier?" in prompt:
            calls.append("split")
            assert body["stream"] and json.loads(prompt.splitlines()[1]) == [
                {"page": 1, "text": "The library opens at 08:00."},
                {"page": 3, "text": "The museum opens at 10:00."},
            ]
            result = "The library [1] opens two hours before the museum [3]."
        elif "WEBPAGE INFO:" in prompt:
            calls.append("preview")
            assert body["stream"] and "open every day" in prompt
            result = {"blocked": False, "quickSummary": "Daily observatory opening hours", "details": [
                {"label": "Site", "icon": "star", "info": "The observatory is open daily."},
                {"label": "Hours", "icon": "clock", "info": "Visit between 09:30 and 18:00."},
            ]}
        elif "Field guide to the northern sky" in prompt or "Unusable model result" in prompt:
            calls.append("responsive")
            assert not body["stream"] and "example.test" not in prompt
            result = {"title": "Northern sky" if "Field guide" in prompt else "Bad\nResult"}
        else:
            raise AssertionError("unexpected model request")
        content = result if isinstance(result, str) else json.dumps(result)
        if not body["stream"]:
            self.reply(200, "application/json", json.dumps({"choices": [{"message": {"content": content}}]}))
            return
        events = []
        for part in (content[:len(content)//2], content[len(content)//2:]):
            events.append("data: " + json.dumps({"choices": [{"delta": {"content": part}}]}))
        self.reply(200, "text/event-stream", "\n\n".join(events + ["data: [DONE]", ""]))

    def reply(self, status, content_type, body):
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


with HTTPServer(("127.0.0.1", 0), Model) as server:
    server.calls, server.errors = [], []
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        run = subprocess.run([sys.argv[1], str(server.server_port)], timeout=30)
    finally:
        server.shutdown()
    assert not server.errors, server.errors
    run.check_returncode()
    assert server.calls == ["tabs", "title", "title", "ask", "split", "preview", "responsive", "responsive"], server.calls
    print("Max remote loopback passed: 8 verified requests including split comparison and one context retry.")
