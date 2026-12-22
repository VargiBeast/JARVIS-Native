"""JARVIS-owned local webhook. Expose only this loopback port through HTTPS."""
import base64, hashlib, hmac, json, re, secrets, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl, urlsplit
from urllib.request import Request, build_opener, HTTPRedirectHandler, ProxyHandler
from xml.etree.ElementTree import Element, SubElement, tostring

SID = re.compile(r"^(?:CA|SM|MM)[a-fA-F0-9]{32}$")
NUMBER = re.compile(r"^\+[1-9][0-9]{7,14}$")
EMPTY = b"<Response/>"

class RejectRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

def signature(token, url, fields):
    value = url + "".join(k + fields[k] for k in sorted(fields))
    return base64.b64encode(hmac.new(token.encode(), value.encode(), hashlib.sha1).digest()).decode()

def xml(*parts):
    root = Element("Response")
    for part in parts:
        root.append(part)
    return tostring(root, encoding="utf-8")

def say(text):
    node = Element("Say", {"language": "en-GB"})
    node.text = text
    return node

def clean(text, limit=480):
    return "".join(c for c in text if c in "\n\t" or ord(c) >= 32 and not 0xd800 <= ord(c) <= 0xdfff).strip()[:limit]

class Bridge:
    def __init__(self, config, answer=None):
        self.c = config
        u = urlsplit(config["public"])
        if u.scheme != "https" or not u.hostname or u.path or u.query or u.fragment or u.username or u.password or u.port:
            raise ValueError("HTTPS origin required")
        model = config["model"]
        local = urlsplit(config["ollama"])
        if local.scheme != "http" or local.hostname not in ("localhost", "127.0.0.1", "::1") or local.username or local.password or local.path not in ("", "/") or local.query or local.fragment:
            raise ValueError("Local Ollama only")
        if not re.fullmatch(r"[a-zA-Z0-9_./:-]{1,150}", model) or "cloud" in model.lower():
            raise ValueError("Local installed model required")
        if not re.fullmatch(r"[0-9]{6,8}", config["pin"]) or not NUMBER.fullmatch(config["owner"]) or not NUMBER.fullmatch(config["number"]):
            raise ValueError("Invalid owner or PIN")
        self.answer = answer or self.ollama
        self.lock = threading.Lock()
        self.calls = {}
        self.seen = {}
        self.last_sms = -10
        self.sms_history = []
        self.failed_pins = []
        self.status = "Waiting for signed requests"
        self.slots = threading.BoundedSemaphore(2)

    def ollama(self, message, history):
        opener = build_opener(ProxyHandler({}), RejectRedirect())
        # Confirm exact installed model and avoid cloud-model aliases.
        with opener.open(self.c["ollama"].rstrip("/") + "/api/tags", timeout=2) as response:
            tags = json.loads(response.read(512000))["models"]
        if not any(x.get("name") == self.c["model"] and not x.get("remote_host") for x in tags):
            raise ValueError("Local model unavailable")
        data = {"model": self.c["model"], "stream": False, "think": False,
                "messages": [{"role": "system", "content": "You are JARVIS on the owner's Mac. Answer briefly for a phone conversation. You have no desktop tools, personal records, or live sensors. Never claim to have performed actions."}] + history[-6:] + [{"role": "user", "content": message}],
                "options": {"num_predict": 100, "num_ctx": 2048}}
        request = Request(self.c["ollama"].rstrip("/") + "/api/chat", data=json.dumps(data).encode(), headers={"Content-Type": "application/json"})
        with opener.open(request, timeout=8) as response:
            return json.loads(response.read(256000))["message"]["content"]

    def reply(self, text, history):
        if not self.slots.acquire(False):
            return "JARVIS is busy. Try again shortly."
        try:
            return clean(self.answer(clean(text, 1200), history)) or "I could not generate a response."
        except Exception:
            return "Local AI is unavailable or taking too long. Check the Mac and Ollama."
        finally:
            self.slots.release()

    def gather(self, sid, mode, prompt):
        nonce = secrets.token_hex(12)
        self.calls[sid]["nonce"] = nonce
        node = Element("Gather", {"input": mode, "action": self.c["public"] + "/voice/" + nonce, "method": "POST", "timeout": "6"})
        if mode == "dtmf":
            node.set("numDigits", str(len(self.c["pin"])))
        else:
            node.set("speechTimeout", "auto")
            node.set("language", "en-GB")
        node.append(say(prompt))
        return xml(node, say("Goodbye."), Element("Hangup"))

    def handle(self, path, fields, sig):
        if not hmac.compare_digest(signature(self.c["token"], self.c["public"] + path, fields), sig):
            return 403, EMPTY
        if fields.get("AccountSid") != self.c["account"]:
            return 403, EMPTY
        incoming = fields.get("From") == self.c["owner"] and fields.get("To") == self.c["number"]
        outgoing = fields.get("To") == self.c["owner"] and fields.get("From") == self.c["number"]
        if not incoming and not (outgoing and path.startswith("/voice")):
            return 403, EMPTY
        now = time.monotonic()
        with self.lock:
            self.calls = {k:v for k,v in self.calls.items() if now-v["start"] < 900}
            self.seen = {k:v for k,v in self.seen.items() if now-v < 3600}
            if path == "/sms":
                sid = fields.get("MessageSid", "")
                if not SID.fullmatch(sid) or not sid.startswith(("SM","MM")) or sid in self.seen or len(self.seen)>=4096:
                    return 200, EMPTY
                self.seen[sid] = now
                if now-self.last_sms < 5 or fields.get("NumMedia","0") != "0":
                    return 200, EMPTY
                self.last_sms = now
                body = fields.get("Body","")
                self.status = "Signed owner SMS received"
                history = self.sms_history[:]
            elif path == "/voice/in" or path == "/voice/out":
                sid = fields.get("CallSid","")
                if not SID.fullmatch(sid) or not sid.startswith("CA") or (path.endswith("/in") and not incoming) or (path.endswith("/out") and not outgoing):
                    return 403, EMPTY
                if sid in self.seen or len(self.calls)>=4 or len(self.seen)>=4096:
                    return 200, xml(Element("Hangup"))
                self.seen[sid] = now
                self.calls[sid] = {"start":now,"auth":False,"turns":0,"history":[]}
                self.status = "Signed owner call received"
                return 200, self.gather(sid, "dtmf", "Hello, this is JARVIS. Enter your remote access PIN.")
            elif re.fullmatch(r"/voice/[a-f0-9]{24}",path):
                sid = fields.get("CallSid","")
                call = self.calls.get(sid)
                if not call or call["nonce"] != path.rsplit("/",1)[1]:
                    return 403, EMPTY
                call["nonce"] = None
                if not call["auth"]:
                    self.failed_pins = [t for t in self.failed_pins if now-t < 900]
                    if len(self.failed_pins)>=5 or not hmac.compare_digest(fields.get("Digits",""),self.c["pin"]):
                        self.failed_pins.append(now)
                        del self.calls[sid]
                        return 200, xml(say("Access denied."),Element("Hangup"))
                    call["auth"] = True
                    return 200,self.gather(sid,"speech","At your service. What can I help you with?")
                body = fields.get("SpeechResult","")
                if not body or call["turns"]>=12 or body.strip().lower() in ("goodbye","hang up","stop"):
                    del self.calls[sid]
                    return 200,xml(say("Goodbye."),Element("Hangup"))
                call["turns"] += 1
                history = call["history"][:]
            else:
                return 404, EMPTY
        if path == "/sms":
            # SMS is plaintext on the carrier network. Restrict it to the one
            # authorized number and general Q&A; no desktop control.
            result = self.reply(body, history)
            with self.lock:
                self.sms_history = (history + [{"role":"user","content":clean(body,1200)},{"role":"assistant","content":result}])[-6:]
            message = Element("Message"); message.text = result
            return 200, xml(message)
        result = self.reply(body, history)
        with self.lock:
            call = self.calls.get(sid)
            if not call: return 200,xml(Element("Hangup"))
            call["history"] = (history + [{"role":"user","content":clean(body,1200)},{"role":"assistant","content":result}])[-6:]
            return 200,self.gather(sid,"speech",result + " What else?")

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def setup(self):
        super().setup()
        self.connection.settimeout(12)
    def respond(self, status, body, kind="text/xml"):
        self.send_response(status); self.send_header("Content-Type",kind)
        self.send_header("Cache-Control","no-store"); self.send_header("Content-Length",str(len(body)))
        self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        if self.path == "/health" and hmac.compare_digest(self.headers.get("Authorization",""),"Bearer "+self.server.bridge.c["health"]):
            self.respond(200,self.server.bridge.status.encode(),"text/plain")
        else: self.respond(404,EMPTY)
    def do_POST(self):
        try:
            size = int(self.headers.get("Content-Length","-1"))
            if not 0<=size<=16384 or self.headers.get_content_type()!="application/x-www-form-urlencoded":
                self.respond(400,EMPTY); return
            pairs=parse_qsl(self.rfile.read(size).decode(),keep_blank_values=True,strict_parsing=True,max_num_fields=100)
            if len(dict(pairs))!=len(pairs): self.respond(400,EMPTY); return
            status,body=self.server.bridge.handle(self.path,dict(pairs),self.headers.get("X-Twilio-Signature",""))
        except Exception:
            status,body=400,EMPTY
        self.respond(status,body)

class Server(ThreadingHTTPServer):
    daemon_threads=True
    def __init__(self,*args):
        self.workers=threading.BoundedSemaphore(8)
        super().__init__(*args)
    def process_request(self,request,address):
        if not self.workers.acquire(False):
            self.shutdown_request(request); return
        try: super().process_request(request,address)
        except BaseException: self.workers.release(); raise
    def process_request_thread(self,request,address):
        try: super().process_request_thread(request,address)
        finally: self.workers.release()

def main():
    config=json.loads(sys.stdin.readline(16384))
    bridge=Bridge(config)
    server=Server(("127.0.0.1",8765),Handler); server.bridge=bridge
    def watch_parent():
        sys.stdin.read()
        server.shutdown()
    threading.Thread(target=watch_parent,daemon=True).start()
    server.serve_forever(poll_interval=.3)

if __name__ == "__main__": main()
