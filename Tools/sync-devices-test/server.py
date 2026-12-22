"""Two stand-ins for Kestrel Lab on other devices: the Wi-Fi sync server of docs/wifi-sync.md, each with a folder of its own.
Usage: server.py <folder>   serves <folder>/PC on 127.0.0.2 and <folder>/Tablet on 127.0.0.3. A file "<name>.off" turns one off."""
import base64, hashlib, hmac, json, os, sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

CODE = "ABCD2345"

def serve(base, name, address):
    root = os.path.join(base, name)
    os.makedirs(root, exist_ok=True)
    keys = {}
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        def log_message(self, *a): pass
        def reply(self, status, body=b"", key=None):
            self.send_response(status)
            self.send_header("Content-Length", str(len(body)))
            if key:
                text = "%d\n%s" % (status, hashlib.sha256(body).hexdigest())
                self.send_header("X-Kestrel-Sign", base64.b64encode(hmac.new(key, text.encode(), "sha256").digest()).decode())
            self.end_headers()
            self.wfile.write(body)
        def handle_any(self):
            body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
            if os.path.exists(root + ".off"): return self.reply(503)
            url = urlsplit(self.path); query = parse_qs(url.query)
            if url.path == "/hello":
                # "changed" is about the device's own lists, never the phone's. The test's own device says which are its own in <name>.own.
                hello = {"name": name, "format": 2}
                if os.path.exists(root + ".own"):
                    own = open(root + ".own").read().strip()
                    digest = hashlib.sha256()
                    for d, _, fs in sorted(os.walk(os.path.join(root, "Devices"))):
                        for f in sorted(fs):
                            if own in d and f.endswith(".json"): digest.update(open(os.path.join(d, f), "rb").read())
                    hello["changed"] = digest.hexdigest()
                with open(root + ".asked", "a") as log: log.write(".")
                return self.reply(200, json.dumps(hello).encode())
            if url.path == "/pair":
                ask = json.loads(body)
                code = hashlib.pbkdf2_hmac("sha256", CODE.encode(), base64.b64decode(ask["salt"]), 200000, 32)
                proof = hmac.new(code, ("pair\n%s\n%s" % (ask["phone"], ask["salt"])).encode(), "sha256").digest()
                if not hmac.compare_digest(proof, base64.b64decode(ask["proof"])): return self.reply(403)
                key, nonce = os.urandom(32), os.urandom(12)
                sealed = AESGCM(code).encrypt(nonce, key, ask["phone"].encode())
                keys[ask["phone"]] = key
                b = lambda x: base64.b64encode(x).decode()
                return self.reply(200, json.dumps({"pc": name, "nonce": b(nonce), "key": b(sealed[:-16]), "tag": b(sealed[-16:])}).encode())
            key = keys.get(self.headers.get("X-Kestrel-Phone"))
            text = "\n".join([self.command, self.path, self.headers.get("X-Kestrel-Time") or "", hashlib.sha256(body).hexdigest()])
            if not key or base64.b64encode(hmac.new(key, text.encode(), "sha256").digest()).decode() != self.headers.get("X-Kestrel-Sign"):
                return self.reply(401)
            if url.path == "/list":
                names = [os.path.relpath(os.path.join(d, f), root) for d, _, fs in os.walk(root) for f in fs if not f.startswith(".")]
                return self.reply(200, json.dumps(names).encode(), key)
            path = os.path.join(root, query["name"][0])
            if self.command == "PUT":
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path + ".part", "wb") as out: out.write(body)
                os.replace(path + ".part", path)
                return self.reply(200)
            if not os.path.isfile(path): return self.reply(404)
            if self.command == "DELETE": os.remove(path); return self.reply(200)
            if self.command == "POST":
                to = os.path.join(root, query["to"][0]); os.makedirs(os.path.dirname(to), exist_ok=True); os.replace(path, to)
                return self.reply(200)
            with open(path, "rb") as f: return self.reply(200, f.read(), key)
        do_GET = do_PUT = do_POST = do_DELETE = handle_any
    ThreadingHTTPServer((address, 52757), Handler).serve_forever()

threading.Thread(target=serve, args=(sys.argv[1], "PC", "127.0.0.2"), daemon=True).start()
serve(sys.argv[1], "Tablet", "127.0.0.3")
