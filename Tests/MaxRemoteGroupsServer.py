"""Only loopback traffic, synthetic data and test credentials."""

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
            assert body["model"] == "fixture" and not body["stream"]
            assert [m["role"] for m in body["messages"]] == ["system", "user"]
            system, user = [m["content"] for m in body["messages"]]
            assert "hidden-" not in json.dumps(body), "an address, private or ungranted tab reached the model"
            field = next(k for k in ["name", "emoji", "color"] if f'field named "{k}"' in system)
            bad = "Malformed" in user
            if field == "name":
                assert "alpha.example" in user and "beta.example" in user
            elif field == "color":
                assert "Colors: " in user and "blue" in user and "red" in user
            if field != "name":
                assert ".example" not in user
            self.server.calls.append((field, bad))
            values = ({"name": "Group 3", "emoji": "not an emoji", "color": "orange"} if bad
                      else {"name": "“旅行”", "emoji": "🧑‍🚀", "color": "Blue"})
            content = json.dumps({field: values[field]})
            reply = json.dumps({"choices": [{"message": {"content": content}}]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(reply)))
            self.end_headers()
            self.wfile.write(reply)
        except Exception as exc:
            self.server.errors.append(str(exc) or type(exc).__name__)
            self.send_error(400)


with HTTPServer(("127.0.0.1", 0), Model) as server:
    server.calls, server.errors = [], []
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        run = subprocess.run([sys.argv[1], str(server.server_port)], timeout=30)
    finally:
        server.shutdown()
    assert not server.errors, server.errors
    run.check_returncode()
    assert sorted(server.calls) == [(k, bad) for k in ["color", "emoji", "name"] for bad in [False, True]], server.calls
    print("Remote groups passed: 3 services, 6 verified completions.")
