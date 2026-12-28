"""Exercise all Notify Me stages through the real HTTP adapter, using only loopback."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import subprocess
import sys
import threading


class Recorder(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        try:
            self.respond()
        except Exception as error:
            self.server.errors.append(str(error) or type(error).__name__)
            self.send_error(400)

    def respond(self):
        assert self.path == "/v1/chat/completions"
        assert self.headers.get("Authorization") == "Bearer test-only"
        assert not self.headers.get("Cookie")
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert body["model"] == "watch" and body["stream"] is False
        assert [m["role"] for m in body["messages"]] == ["system", "user"]
        assert not any(tag in json.dumps(body) for tag in
                       ("hidden-value", "shop.example.com", "Example Shop", "/profiles/")), "leaked watch metadata"
        system, text = [m["content"] for m in body["messages"]]
        stage = system.split("Notify Me stage: ")[1].split(".")[0]
        self.server.calls.append(stage)
        assert "JSON" in system
        if stage in ("condition", "question"):
            assert "SENTENCE:" in text and "Price: $120" not in text
            price = "$100" in text
            if stage == "condition":
                result = dict(number="price" if price else "", direction="fallsBelow" if price else "none",
                              amount="$100" if price else "", isReduction=False)
            else:
                result = dict(question="Is the price below $100?" if price else "Is it in stock?")
        elif stage == "amounts":
            assert "Price: $120" in text
            result = dict(before="$120", after="$95") if "$95" in text else dict(before="", after="$120")
        elif stage in ("evidence", "line", "lines"):
            assert "In stock - ships today" in text and "Is it in stock?" in text
            result = dict(line=1) if stage == "evidence" else dict(answer="yes" if stage == "lines" else "doesNotSay")
        elif stage == "anyChange":
            assert "Price: $95" in text and "Price: $120" in text
            result = dict(summary="A new price.", matches="yes" if self.server.calls.count(stage) == 1 else True)
        else:
            raise AssertionError("unexpected stage")
        data = json.dumps({"choices": [{"message": {"content": json.dumps(result)}}]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


with HTTPServer(("127.0.0.1", 0), Recorder) as server:
    server.calls, server.errors = [], []
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        run = subprocess.run([sys.argv[1], "--loopback", str(server.server_port)], timeout=30)
    finally:
        server.shutdown()
    assert not server.errors, server.errors
    run.check_returncode()
    assert server.calls == ["condition", "question", "amounts", "amounts", "condition", "question",
                            "evidence", "line", "lines", "anyChange", "anyChange"], server.calls
    print("Notify Me loopback: 7 stages, 11 requests verified.")
