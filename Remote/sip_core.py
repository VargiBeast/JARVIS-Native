"""Provider-independent authorization, local AI and speech for JARVIS SIP."""
import array
from datetime import datetime, timezone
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
    """Exact account identity; tolerate only recognized routing attributes.
    Never trust display names, another domain, URI headers, or an encoded user."""
    if not isinstance(value, str) or len(value)>1024: return None
    value=value.strip()
    if "<" in value or ">" in value:
        m=re.fullmatch(r'[^<>]*<([^<>]+)>\s*',value)
        if not m: return None
        value=m.group(1)
    m=re.fullmatch(r"(?i:sips?):("+USER+r")@(?i:sip\.linphone\.org)(?::(?:5060|5061))?((?:;[^;?<>@\s]+)*)", value)
    if not m: return None
    seen=set()
    for p in m.group(2).split(";")[1:]:
        name,_,val=p.partition("="); name=name.lower()
        if name in seen: return None
        seen.add(name)
        if name=="transport" and val.lower()=="tls": continue
        if name=="gr" and re.fullmatch(r"[A-Za-z0-9_.:%+\-]{1,180}",val): continue
        return None
    return m.group(1)

def mime_type(value):
    return str(value).split(";",1)[0].strip().lower()

def parse_message(content_type, body, sender, recipient):
    """Allow basic text and the unencrypted CPIM text subset. Require the
    envelope sender and recipient to agree with the authorized SIP identities."""
    if not isinstance(body,str) or len(body)>16000: return None
    kind=mime_type(content_type)
    if kind=="text/plain": return clean(body)
    if kind!="message/cpim": return None
    parts=re.split(r"\r?\n\r?\n",body,maxsplit=2)
    if len(parts)!=3: return None
    def headers(block):
        result={}
        for line in block.splitlines():
            key,sep,val=line.partition(":")
            key=key.strip().lower()
            if not sep or not key or key in result: return None
            result[key]=val.strip()
        return result
    envelope,content=headers(parts[0]),headers(parts[1])
    if envelope is None or content is None: return None
    if identity(envelope.get("from",""))!=sender or identity(envelope.get("to",""))!=recipient: return None
    if mime_type(content.get("content-type",""))!="text/plain": return None
    if content.get("content-transfer-encoding","").lower() not in ("","8bit","binary"): return None
    return clean(parts[2])

def cpim_message(sender,recipient,text):
    text=clean(text,480)
    return ("From: <sip:"+sender+"@"+DOMAIN+">\r\nTo: <sip:"+recipient+"@"+DOMAIN+">\r\n"
            "DateTime: "+datetime.now(timezone.utc).isoformat(timespec="seconds")+"\r\n\r\n"
            "Content-type: text/plain; charset=utf-8\r\nContent-Length: "+str(len(text.encode("utf-8")))+"\r\n\r\n"+text)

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
        if text.upper().startswith("PIN "):
            digits=text[4:].strip()
            if self.pin(digits):
                self.sms_until=now+3600; return "reply","Access confirmed for one hour. Send your message."
            return "reply","Access denied."
        if now>=self.sms_until:
            return "reply","Send PIN followed by your six to eight digit call PIN to authorize chat."
        if not text: return "reject",None
        if now-self.last_message<1: return "reply","Please wait a moment before sending another message."
        self.last_message=now
        return "ask",text

def is_callback_request(text):
    """Only an explicit, authenticated owner request—not an AI response."""
    return clean(text,120).lower().strip(".!? ") in (
        "call me","call me back","please call me","please call me back","ring me","ring me back")

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs): return None

class LocalAIError(Exception): pass

def model_tag(value):
    # Names with a registry port can have a colon before the final slash.
    return value if ":" in value.rsplit("/",1)[-1] else value+":latest"

def installed_model(c):
    opener=build_opener(ProxyHandler({}),NoRedirect())
    try:
        with opener.open(c["ollama"].rstrip("/")+"/api/tags",timeout=5) as r:
            tags=json.loads(r.read(512000))["models"]
    except Exception as e: raise LocalAIError("Local Ollama is not reachable. Open Ollama on your Mac.") from e
    for item in tags:
        name=item.get("name","")
        if model_tag(name)==model_tag(c["model"]) and not item.get("remote_host") and "cloud" not in name.lower(): return name
    raise LocalAIError("The selected local Ollama model is not installed. Check JARVIS AI settings.")

def ollama(c,message,history):
    opener=build_opener(ProxyHandler({}),NoRedirect())
    host=c["ollama"].rstrip("/")
    selected=installed_model(c)
    data={"model":selected,"stream":False,"think":False,"options":{"num_predict":120,"num_ctx":2048},
          "keep_alive":"5m","messages":[{"role":"system","content":"You are JARVIS answering the owner through a phone call or private message. Answer briefly; you have no access to desktop actions, files, private records, or live sensors."}]+history[-6:]+[{"role":"user","content":message}]}
    req=Request(host+"/api/chat",data=json.dumps(data).encode(),headers={"Content-Type":"application/json"})
    try:
        with opener.open(req,timeout=90) as r:
            response=clean(json.loads(r.read(256000))["message"]["content"],480)
            if response: return response
            raise LocalAIError("The local model returned no text. Try another installed model.")
    except LocalAIError: raise
    except Exception as e: raise LocalAIError("Local AI did not answer. Check Ollama and retry.") from e

def speech_paths(c):
    """Keep configured files first, then discover known local Whisper installs."""
    candidates=[c.get("whisper",""),"/opt/homebrew/bin/whisper-cli","/usr/local/bin/whisper-cli"]
    executable=next((p for p in candidates if os.path.isabs(p) and os.path.isfile(p) and os.access(p,os.X_OK)),None)
    root=os.path.expanduser("~/.local/share/whisper")
    models=[c.get("whisper_model","")]+[os.path.join(root,m) for m in ("ggml-base.bin","ggml-small.bin","ggml-tiny.bin")]
    model=next((p for p in models if os.path.isabs(p) and os.path.isfile(p) and os.access(p,os.R_OK)),None)
    return executable,model

def speech_ready(c):
    return all(speech_paths(c))

def transcribe(c,path):
    if not speech_ready(c):
        raise ValueError("Install a local Whisper model")
    executable,model=speech_paths(c)
    result=subprocess.run([executable,"-m",model,"-f",path,"-l",c.get("language") or "auto","-nt","-np"],
                          timeout=35,capture_output=True,check=True,text=True)
    return clean(result.stdout)

def synthesize(text,path):
    # macOS system voice, no paid API. -o writes a file, never local speakers.
    aiff=path+".aiff"; source=path+".txt"
    try:
        with open(source,"w",encoding="utf-8") as f: f.write(clean(text,480))
        subprocess.run(["/usr/bin/say","-o",aiff,"-f",source],timeout=20,check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        subprocess.run(["/usr/bin/afconvert","-f","WAVE","-d","LEI16@16000","-c","1",aiff,path],timeout=12,check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        with wave.open(os.fspath(path),"rb") as f:
            if f.getnframes()<1600 or f.getnchannels()!=1 or f.getsampwidth()!=2 or f.getframerate()!=16000:
                raise ValueError("Invalid speech audio")
            return f.getnframes()/f.getframerate()
    finally:
        for temporary in (aiff,source):
            try: os.unlink(temporary)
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


def finalized_recording(path):
    """PJSIP 2.17 queues recorder removal on the media clock thread.
    Wait for the RIFF header to match the complete file, not just its existence.
    """
    try:
        size=os.path.getsize(path)
        with open(path,"rb") as f:
            header=f.read(12)
        if (len(header)!=12 or header[:4]!=b"RIFF" or header[8:]!=b"WAVE"
                or int.from_bytes(header[4:8],"little")+8!=size):
            return False
        with wave.open(os.fspath(path),"rb") as f:
            return (f.getnchannels()==1 and f.getsampwidth()==2 and f.getframerate()==16000
                    and f.getnframes()*2<=size-44 and f.getnframes()<=400000)
    except (OSError,EOFError,wave.Error,TypeError):
        return False
