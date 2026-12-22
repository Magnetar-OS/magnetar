"""Forwards to an S3 server and reverses the keys in its listings.

usage: s3-unsorted-proxy.py LISTEN_PORT SERVER_PORT

For tests/publish-packages.sh: R2 lists keys out of byte order. Headers go
through untouched, so the client's request signature still verifies.
"""
import http.client
import re
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LISTEN, SERVER = int(sys.argv[1]), int(sys.argv[2])
CONTENTS = re.compile(rb"<Contents>.*?</Contents>", re.S)


class Proxy(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def forward(self) -> None:
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        server = http.client.HTTPConnection("127.0.0.1", SERVER)
        server.putrequest(self.command, self.path, skip_host=True, skip_accept_encoding=True)
        for name, value in self.headers.items():
            if name.lower() != "expect":
                server.putheader(name, value)
        server.endheaders(body)
        answer = server.getresponse()
        data = answer.read()
        entries = CONTENTS.findall(data) if b"<ListBucketResult" in data[:300] else []
        if entries:
            start = data.index(entries[0])
            end = data.rindex(entries[-1]) + len(entries[-1])
            data = data[:start] + b"".join(reversed(entries)) + data[end:]
        self.send_response(answer.status)
        for name, value in answer.getheaders():
            if name.lower() not in ("content-length", "transfer-encoding", "connection"):
                self.send_header(name, value)
        length = answer.getheader("Content-Length") if self.command == "HEAD" else str(len(data))
        self.send_header("Content-Length", length or "0")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    do_GET = do_PUT = do_POST = do_DELETE = do_HEAD = forward

    def log_message(self, *args: object) -> None:
        pass


ThreadingHTTPServer(("127.0.0.1", LISTEN), Proxy).serve_forever()
