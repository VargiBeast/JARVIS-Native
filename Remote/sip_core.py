"""Provider-independent authorization, local AI and speech for JARVIS SIP."""
import array
import hmac
import json
import os
import re
import ssl
import subprocess
import sys
import time
import wave
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, HTTPRedirectHandler, ProxyHandler

DOMAIN = "sip.linphone.org"
USER = r"[A-Za-z0-9][A-Za-z0-9_.-]{0,63}"
def identity(value):
    """Parse only a literal SIP identity, not a display name or prefix match."""
    value = value.strip()
    if "<" in value or ">" in value:
        m = re.fullmatch(r'[^<>]*<([^<>]+)>\s*', value)
        if not m:
            return None
        value = m.group(1)
    match = re.fullmatch(r"(?:sips?):(" + USER + r")@sip\.linphone\.org(?:;transport=tls)?", value)
    return match.group(1) if match else None

def clean(value, limit=1200):
    return "".join(c for c in str(value) if c in "\n\t" or ord(c)>=32 and not 0xd800<=ord(c)<=0xdfff).strip()[:limit]

def validate(c):
    for k in ("user", "owner"):
        if not re.fullmatch(USER, c.get(k,"")):
            raise ValueError("Invalid SIP identity")
    if c["user"] == c["owner"] or not c.get("password") or len(c["password"]) > 512:
        raise ValueError("Two distinct SIP accounts and a password required")
    if not re.fullmatch(r"[0-9]{6,8}", c.get("pin","")):
        raise ValueError("A 6–8 digit PIN is required")
    if not re.fullmatch(r"[A-Fa-f0-9-]{64,80}", c.get("health","")):
        raise ValueError("A random local control key is required")
    local = urlsplit(c["ollama"])
    if local.scheme != "http" or local.hostname not in ("localhost","127.0.0.1","::1") or local.username or local.password or local.path not in ("","/") or local.query or local.fragment:
        raise ValueError("Local Ollama only")
    if not re.fullmatch(r"[A-Za-z0-9_./:-]{1,150}",c["model"]) or "cloud" in c["model"].lower():
        raise ValueError("Local installed model required")

class Access:
    def __init__(self,c,clock=time.monotonic):
        validate(c)
        self.c=c; self.clock=clock
        self.failed=[]; self.sms_until=0; self.last_message=-1e9
    def owner(self,uri):
        return identity(uri)==self.c["owner"]
    def locked(self):
        now=self.clock()
        self.failed=[t for t in self.failed if now-t<900]
        return len(self.failed)>=5
    def pin(self,digits):
        if self.locked():
            return False
        if hmac.compare_digest(digits,self.c["pin"]):
            return True
        self.failed.append(self.clock()); return False
    def message(self,uri,text):
        if not self.owner(uri) or self.locked(): return "reject",None
        now=self.clock(); text=clean(text)
        if now-self.last_message<2: return "reject",None
        self.last_message=now
        if text.upper().startswith("PIN "):
            digits=text[4:].strip()
            if self.pin(digits):
                self.sms_until=now+3600; return "reply","Access confirmed for one hour. Send your message."
            return "reply","Access denied."
        if now>=self.sms_until:
            return "reply","Send PIN followed by your six to eight digit call PIN to authorize chat."
        if not text: return "reject",None
        return "ask",text

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs): return None

def ollama(c,message,history):
    opener=build_opener(ProxyHandler({}),NoRedirect())
    host=c["ollama"].rstrip("/")
    with opener.open(host+"/api/tags",timeout=4) as r:
        tags=json.loads(r.read(512000))["models"]
    if not any(x.get("name")==c["model"] and not x.get("remote_host") for x in tags):
        raise ValueError("Installed model unavailable")
    data={"model":c["model"],"stream":False,"think":False,"options":{"num_predict":100,"num_ctx":2048},
          "messages":[{"role":"system","content":"You are JARVIS answering the owner through a phone call or private message. Answer briefly; you have no access to desktop actions, files, private records, or live sensors."}]+history[-6:]+[{"role":"user","content":message}]}
    req=Request(host+"/api/chat",data=json.dumps(data).encode(),headers={"Content-Type":"application/json"})
    with opener.open(req,timeout=30) as r:
        return clean(json.loads(r.read(256000))["message"]["content"],480) or "I could not generate a response."

def speech_ready(c):
    return os.path.isabs(c["whisper"]) and os.access(c["whisper"],os.X_OK) and os.path.isfile(c["whisper_model"])

def transcribe(c,path):
    if not speech_ready(c):
        raise ValueError("Install a local Whisper model")
    result=subprocess.run([c["whisper"],"-m",c["whisper_model"],"-f",path,"-l",c.get("language") or "auto","-nt","-np"],
                          timeout=35,capture_output=True,check=True,text=True)
    return clean(result.stdout)

def synthesize(text,path):
    # macOS system voice, no paid API. -o writes a file, never local speakers.
    aiff=path+".aiff"
    try:
        subprocess.run(["/usr/bin/say","-o",aiff,"--",clean(text,480)],timeout=12,check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        subprocess.run(["/usr/bin/afconvert","-f","WAVE","-d","LEI16@16000","-c","1",aiff,path],timeout=12,check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        with wave.open(path,"rb") as f:
            return f.getnframes()/f.getframerate()
    finally:
        try: os.unlink(aiff)
        except FileNotFoundError: pass

def voice_present(path,threshold=240):
    # Recorder may not have finalized the RIFF length. Sample its latest
    # PCM tail (16 kHz mono); this is only a silence heuristic, not recognition.
    try:
        with open(path,"rb") as f:
            f.seek(0,2); size=f.tell()
            if size < 4000: return False
            n=min(16000,(size-44)//2*2)
            f.seek(-n,2); raw=f.read(n)
        data=array.array("h"); data.frombytes(raw)
        if sys.byteorder!="little": data.byteswap()
        return bool(data) and sum(s*s for s in data)/len(data)>=threshold*threshold
    except OSError:
        return False
