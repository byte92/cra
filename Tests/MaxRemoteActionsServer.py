"""Only a local server receives synthetic search and download metadata."""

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
            assert self.path == "/v1/chat/completions"
            assert self.headers.get("Authorization") == "Bearer test-only"
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert body["model"] == "fixture" and body["stream"] is False
            assert [m["role"] for m in body["messages"]] == ["system", "user"]
            assert "hidden-" not in json.dumps(body), "unexpected private metadata"
            prompt = body["messages"][-1]["content"]
            self.server.calls.append(prompt)
            if prompt == "find coffee and tea":
                answer = {"title": "Beverages", "format": "split", "searches": [
                    {"query": "coffee", "count": 5}, {"query": "tea", "count": 2},
                    {"query": "unrelated", "count": 1},
                ]}
            elif prompt == "find music":
                answer = {"title": "Music", "format": "tab", "searches": [{"query": "music site:other.invalid", "count": 1}]}
            elif prompt == "find maps":
                self.send_error(502)
                return
            else:
                assert "Original filename: 'report_456.PDF'" in prompt and "Source domain: 'source.test'" in prompt
                if "Source tab title: ''" in prompt:
                    answer = {"newName": "../unsafe.pdf"}
                else:
                    assert "Source tab title: 'Annual figures'" in prompt
                    answer = {"newName": "Annual Report.txt"}
            data = json.dumps({"choices": [{"message": {"content": json.dumps(answer)}}]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        except Exception as error:
            self.server.errors.append(str(error) or type(error).__name__)
            self.send_error(400)


with HTTPServer(("127.0.0.1", 0), Model) as server:
    server.calls, server.errors = [], []
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        run = subprocess.run([sys.argv[1], str(server.server_port)], timeout=35)
    finally:
        server.shutdown()
    assert not server.errors, server.errors
    run.check_returncode()
    assert len(server.calls) == 5, len(server.calls)
    print("Max remote actions passed: Instant Links, download rename and undo, 5 verified requests.")
