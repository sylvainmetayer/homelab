"""Faux flux TBM (GET : une perturbation du bus 31) et faux ntfy (POST : noté dans ntfy.jsonl, à côté)."""

import http.server
import json
import os

FEED = {"Siri": {"ServiceDelivery": {"GeneralMessageDelivery": [{"GeneralMessage": [{
    "InfoMessageIdentifier": {"value": "m1"},
    "InfoChannelRef": {"value": "Perturbation"},
    "ValidUntilTime": "2099-01-01T00:00:00Z",
    "Content": {
        "LineRef": [{"value": "bordeaux:Line:31:LOC"}],
        "Message": [{"MessageType": "shortMessage", "MessageText": {"value": "Travaux"}}],
    },
}]}]}}}


LOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ntfy.jsonl")


class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, payload):
        body = json.dumps(payload).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self.reply(FEED)

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        with open(LOG, "a", encoding="utf-8") as file:
            file.write(json.dumps({"authorization": self.headers["Authorization"], **body}) + "\n")
        self.reply({})


http.server.HTTPServer(("127.0.0.1", 18085), Handler).serve_forever()  # NOSONAR
