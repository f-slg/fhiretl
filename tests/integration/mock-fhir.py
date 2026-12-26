from http.server import BaseHTTPRequestHandler, HTTPServer
import json

posts = {}
metadata = {}

class Handler(BaseHTTPRequestHandler):
    def send_json(self, status, value):
        data = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/fhir+json")
        if not self.path.startswith("/nosentinel"):
            self.send_header("X-Fhiretl-Synthetic-Mock", "fhiretl-mock-v1")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path == "/stats":
            self.send_json(200, {"posts": posts, "metadata": metadata})
            return
        if not self.path.endswith("/metadata"):
            self.send_json(404, {})
            return
        route = self.path.rsplit("/", 1)[0]
        metadata[route] = metadata.get(route, 0) + 1
        if route == "/retry" and metadata[route] == 1:
            self.send_json(503, {})
            return
        self.send_json(200, {
            "resourceType": "CapabilityStatement",
            ("fhirVersionExtra" if route == "/partialmeta" else "fhirVersion"): "5.0.0" if route == "/unsupported" else "4.0.1",
            "rest": [{"mode": "server", "interaction": [{"code": "transaction"}],
                      "resource": [{"type": "Patient", "interaction": [{"code": "update"}],
                                    "versioning": "versioned-update",
                                    "conditionalUpdate": route != "/nocond"}]}]
        })

    def do_POST(self):
        path = self.path
        posts[path] = posts.get(path, 0) + 1
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert req["type"] == "transaction"
        assert all(e["request"]["ifMatch"] == 'W/"1"' for e in req["entry"])
        if path == "/reject":
            self.send_json(412, {"resourceType": "OperationOutcome", "issue": [
                {"severity":"error", "code":"conflict", "diagnostics":"SYNTHETIC_SECRET"}]})
            return
        if path == "/ambiguous":
            self.send_json(503, {"resourceType": "OperationOutcome", "issue": [
                {"severity":"error", "code":"exception", "diagnostics":"SYNTHETIC_SECRET"}]})
            return
        if path == "/nonjson":
            data = b"https://example.invalid/not-json"
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        if path == "/redirect":
            self.send_response(307)
            self.send_header("Location", "http://127.0.0.1:8765/escaped")
            self.end_headers()
            return
        entries = [{("responseExtra" if path == "/partialresponse" else "response"): {("statusExtra" if path == "/partialstatus" else "status"):"200 OK",
                   ("locationExtra" if path == "/partiallocation" else "location"): "Patient/" + ("wrong" if path == "/wrong" else e["resource"]["id"]) + "/_history/2",
                   "outcome":{"resourceType":"OperationOutcome","issue":[
                     {"severity":"warning","code":"informational","diagnostics":"SYNTHETIC_SECRET"}]}}}
                   for e in req["entry"]]
        self.send_json(200, {"resourceType":"Bundle","type":"transaction-response",("entryExtra" if path == "/partialentry" else "entry"):entries})

HTTPServer(("127.0.0.1", 8765), Handler).serve_forever()
