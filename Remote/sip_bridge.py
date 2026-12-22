"""Headless SIP user agent. Real SIP signalling/RTP; no Twilio or public HTTP."""
import gc
import hmac
import json
import os
import queue
import signal
import ssl
import sys
import tempfile
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, HTTPServer

# Isolated Python (-I) does not search the signed script's own directory.
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from sip_core import Access, DOMAIN, clean, ollama, speech_ready, synthesize, transcribe, voice_present
import pjsua2 as pj

def uri(user): return "sip:" + user + "@" + DOMAIN

class Talk(pj.Call):
    def __init__(self, owner, call_id=pj.PJSUA_INVALID_ID):
        super().__init__(owner.account, call_id)
        self.owner=owner; self.phase="connecting"; self.start=time.monotonic()
        self.media=None; self.recorder=None; self.player=None; self.future=None
        self.path=None; self.deadline=0; self.digits=""; self.turns=0
        self.history=[]; self.next_phase=""; self.heard=False; self.last_voice=0; self.last_check=0

    def onCallState(self, prm):
        info=self.getInfo()
        if info.state == pj.PJSIP_INV_STATE_DISCONNECTED:
            self.phase="ended"; self.owner.note("Call ended (SIP " + str(info.lastStatusCode) + ")")
        elif info.state == pj.PJSIP_INV_STATE_CONFIRMED:
            self.owner.note("Call connected; awaiting PIN")
            self.begin_media()
        elif info.state == pj.PJSIP_INV_STATE_EARLY:
            self.owner.note("SIP call ringing or connecting")

    def onCallMediaState(self, prm):
        self.begin_media()

    def begin_media(self):
        if self.phase!="connecting" or self.getInfo().state!=pj.PJSIP_INV_STATE_CONFIRMED: return
        try:
            self.media=self.getAudioMedia(-1)
        except pj.Error:
            return
        self.speak("Hello, this is JARVIS. Enter your access PIN using your keypad.", "pin")

    def onDtmfDigit(self, prm):
        if self.phase=="pin" and prm.digit in "0123456789" and len(prm.digit)==1:
            self.digits+=prm.digit
            if len(self.digits)>=len(self.owner.c["pin"]):
                good=self.owner.access.pin(self.digits)
                self.digits=""
                if good:
                    self.speak("At your service. Speak after this message. Press pound when finished, or wait for a pause.", "record")
                else: self.speak("Access denied.", "hangup")
        elif self.phase=="record" and prm.digit=="#":
            self.finish_recording()

    def hangup(self):
        if self.phase=="ended": return
        try: self.hangup_sip()
        except pj.Error: self.phase="ended"
    def hangup_sip(self):
        self.phase="closing"
        super().hangup(pj.CallOpParam())

    def file(self):
        return os.path.join(self.owner.tmp.name,uuid.uuid4().hex+".wav")
    def drop_media(self):
        if self.player is not None:
            try: self.player.stopTransmit(self.media)
            except pj.Error: pass
            self.player=None
        if self.recorder is not None:
            try: self.media.stopTransmit(self.recorder)
            except pj.Error: pass
            self.recorder=None
        # SWIG finalizes recorder/WAV on destruction.
    def remove_file(self):
        if self.path:
            try: os.unlink(self.path)
            except OSError: pass
            self.path=None

    def speak(self,text,next_phase):
        self.drop_media(); self.remove_file()
        self.phase="synth"; self.next_phase=next_phase
        self.path=self.file()
        self.future=self.owner.pool.submit(synthesize,text,self.path)
    def begin_recording(self):
        self.drop_media(); self.remove_file()
        if self.turns>=12: self.speak("That is all for this call. Goodbye.", "hangup"); return
        self.path=self.file()
        self.recorder=pj.AudioMediaRecorder()
        self.recorder.createRecorder(self.path)
        self.media.startTransmit(self.recorder)
        self.phase="record"; self.deadline=time.monotonic()+12
        self.heard=False; self.last_voice=0; self.last_check=0

    def finish_recording(self):
        if self.phase!="record": return
        self.drop_media()
        if not self.heard and not voice_present(self.path):
            self.speak("I did not hear speech. Please try again.", "record")
            self.turns+=1; return
        self.phase="thinking"; self.turns+=1
        self.future=self.owner.pool.submit(self.answer,self.path,list(self.history))

    def answer(self,path,history):
        try:
            text=transcribe(self.owner.c,path)
            if not text: return "","I didn't catch that. Please try again."
            if text.lower().strip(".!? ") in ("goodbye","hang up","stop"): return text,None
            return text,ollama(self.owner.c,text,history)
        except Exception:
            return "","Local speech recognition or AI is unavailable. Check Whisper and Ollama on your Mac."

    def tick(self):
        now=time.monotonic()
        if self.phase in ("ended","closing"): return
        if now-self.start>900 or (self.phase=="connecting" and now-self.start>50):
            self.hangup(); return
        if self.phase in ("synth","thinking") and self.future.done():
            mode=self.phase; future=self.future; self.future=None
            try: result=future.result()
            except Exception: self.hangup(); return
            if mode=="synth":
                self.player=pj.AudioMediaPlayer()
                self.player.createPlayer(self.path,pj.PJMEDIA_FILE_NO_LOOP)
                self.player.startTransmit(self.media)
                self.phase="play"; self.deadline=now+result+0.20
            else:
                self.remove_file()
                text,reply=result
                if reply is None: self.speak("Goodbye.", "hangup"); return
                if text:
                    self.history=(self.history+[{"role":"user","content":text},{"role":"assistant","content":reply}])[-6:]
                self.speak(reply,"record")
        elif self.phase=="play" and now>=self.deadline:
            self.drop_media(); self.remove_file()
            if self.next_phase=="pin":
                self.phase="pin"; self.deadline=now+30
            elif self.next_phase=="hangup": self.hangup()
            else: self.begin_recording()
        elif self.phase=="pin" and now>=self.deadline: self.hangup()
        elif self.phase=="record":
            if now-self.last_check>=.35:
                self.last_check=now
                if voice_present(self.path):
                    self.heard=True; self.last_voice=now
            if now>=self.deadline or self.heard and now-self.last_voice>1.5:
                self.finish_recording()

    def close(self):
        self.drop_media()
        if self.future is None or self.future.done(): self.remove_file()
        elif self.path:
            path=self.path
            def cleanup(_):
                try: os.unlink(path)
                except OSError: pass
            self.future.add_done_callback(cleanup)
            self.path=None

class Account(pj.Account):
    def __init__(self,owner):
        super().__init__(); self.owner=owner
    def onRegState(self,prm):
        info=self.getInfo()
        self.owner.registered=bool(info.regIsActive and 200<=int(info.regStatus)<300)
        self.owner.note("Registered with Linphone" if self.owner.registered else "Registration SIP "+str(info.regStatus))
    def onIncomingCall(self,prm):
        call=Talk(self.owner,prm.callId)
        try:
            allowed=self.owner.access.owner(call.getInfo().remoteUri) and self.owner.registered and not self.owner.access.locked()
            busy=self.owner.call is not None or not self.owner.voice_ready
            if not allowed or busy:
                op=pj.CallOpParam(); op.statusCode=pj.PJSIP_SC_BUSY_HERE if allowed else pj.PJSIP_SC_DECLINE
                # Hold rejected object until the DISCONNECTED callback.
                self.owner.rejected.append(call); call.answer(op); return
            self.owner.call=call
            op=pj.CallOpParam(True); op.statusCode=pj.PJSIP_SC_OK
            op.opt.audioCount=1; op.opt.videoCount=0
            call.answer(op)
            self.owner.note("Authorized incoming SIP call; awaiting PIN")
        except pj.Error: self.owner.note("Incoming SIP call could not be accepted")
    def onInstantMessage(self,prm):
        if not self.owner.registered or prm.contentType.lower().split(";")[0]!="text/plain": return
        mode,body=self.owner.access.message(prm.fromUri,prm.msgBody)
        if mode=="reply":
            self.owner.send(body)
        elif mode=="ask":
            if self.owner.message_future is not None:
                self.owner.send("JARVIS is busy. Please try again."); return
            self.owner.message_text=body
            self.owner.message_future=self.owner.pool.submit(ollama,self.owner.c,body,list(self.owner.history))
    def onInstantMessageStatus(self,prm):
        self.owner.note("Message accepted by SIP service" if 200<=int(prm.code)<300 else "Message SIP "+str(prm.code))

class Phone:
    def __init__(self,c):
        self.c=c; self.access=Access(c); self.registered=False; self.call=None; self.rejected=[]
        self.voice_ready=speech_ready(c)
        self.tmp=tempfile.TemporaryDirectory(prefix="jarvis-sip-")
        os.chmod(self.tmp.name,0o700)
        self.pool=ThreadPoolExecutor(max_workers=2)
        self.message_future=None; self.message_text=""; self.history=[]
        self.status="Connecting to Linphone"
        self.commands=queue.Queue(maxsize=8); self.last_call=-1e9
        self.ep=pj.Endpoint(); self.ep.libCreate()
        config=pj.EpConfig()
        config.uaConfig.threadCnt=0; config.uaConfig.mainThreadOnly=True
        config.uaConfig.maxCalls=4
        config.uaConfig.stunServer.append("stun.linphone.org:3478")
        config.logConfig.level=0; config.logConfig.consoleLevel=0; config.logConfig.msgLogging=False
        config.medConfig.clockRate=16000; config.medConfig.sndClockRate=16000
        config.medConfig.channelCount=1
        self.ep.libInit(config)
        transport=pj.TransportConfig(); transport.port=0
        transport.tlsConfig.verifyServer=True
        transport.tlsConfig.CaListFile=ssl.get_default_verify_paths().cafile or "/etc/ssl/cert.pem"
        tid=self.ep.transportCreate(pj.PJSIP_TRANSPORT_TLS,transport)
        self.ep.libStart()
        self.ep.audDevManager().setNullDev()
        account=pj.AccountConfig()
        account.idUri=uri(c["user"])
        account.regConfig.registrarUri="sip:"+DOMAIN+";transport=tls"
        account.sipConfig.proxies.append("sip:"+DOMAIN+";transport=tls;lr")
        account.sipConfig.authCreds.append(pj.AuthCredInfo("digest","*",c["user"],0,c["password"]))
        account.sipConfig.transportId=tid
        account.natConfig.iceEnabled=True
        account.mediaConfig.srtpUse=pj.PJMEDIA_SRTP_MANDATORY
        account.mediaConfig.srtpSecureSignaling=1
        self.account=Account(self); self.account.create(account)
        buddy_config=pj.BuddyConfig(); buddy_config.uri=uri(c["owner"])+";transport=tls"; buddy_config.subscribe=False
        self.buddy=pj.Buddy(); self.buddy.create(self.account,buddy_config)

    def note(self,status): self.status=status
    def send(self,text):
        param=pj.SendInstantMessageParam(); param.contentType="text/plain"; param.content=clean(text,480)
        try: self.buddy.sendInstantMessage(param)
        except pj.Error: self.note("SIP message could not be sent"); return False
        return True
    def command(self,name,body):
        if name=="hangup":
            if self.call: self.call.hangup()
            return 200,"Hang-up requested"
        if not self.registered: return 409,"Linphone is not registered"
        if name=="call":
            if not self.voice_ready: return 409,"Local Whisper is not configured"
            if self.call or time.monotonic()-self.last_call<60: return 409,"Call already active or requested recently"
            if self.access.locked(): return 409,"PIN access temporarily locked"
            self.call=Talk(self)
            try:
                op=pj.CallOpParam(True); op.opt.audioCount=1; op.opt.videoCount=0
                self.call.makeCall(uri(self.c["owner"])+";transport=tls",op)
                self.last_call=time.monotonic()
                return 200,"SIP call requested; wait for the phone to ring"
            except pj.Error: self.call=None; return 500,"SIP call could not be requested"
        if name=="message":
            if not isinstance(body,dict) or not isinstance(body.get("text"),str) or not clean(body["text"],480): return 400,"Enter a message"
            return (200,"Message submitted; delivery not confirmed") if self.send(body["text"]) else (500,"SIP message could not be submitted")
        return 404,"Unknown command"
    def tick(self):
        self.ep.libHandleEvents(20)
        if self.call:
            if self.call.phase=="ended":
                self.call.close(); self.call=None
            else:
                try: self.call.tick()
                except Exception: self.note("Voice media error"); self.call.hangup()
        self.rejected=[c for c in self.rejected if c.phase!="ended"]
        if self.message_future is not None and self.message_future.done():
            try: result=self.message_future.result()
            except Exception: result="Local Ollama unavailable."
            self.history=(self.history+[{"role":"user","content":self.message_text},{"role":"assistant","content":result}])[-6:]
            self.message_future=None; self.send(result)
        try: name,body,reply=self.commands.get_nowait()
        except queue.Empty: return
        try: reply.put_nowait(self.command(name,body))
        except Exception: reply.put_nowait((500,"SIP command failed"))
    def close(self):
        if self.call:
            self.call.close()
            try: self.call.hangup()
            except Exception: pass
        # Drop Python wrappers before releasing the PJSIP runtime.
        self.call=None; self.rejected.clear()
        self.buddy=None
        try: self.account.setRegistration(False)
        except pj.Error: pass
        self.account=None
        gc.collect()
        self.ep.libDestroy()
        self.pool.shutdown(wait=True,cancel_futures=True)
        self.tmp.cleanup()

class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def setup(self): super().setup(); self.connection.settimeout(4)
    def respond(self,code,data):
        raw=json.dumps(data).encode()
        self.send_response(code); self.send_header("Content-Type","application/json"); self.send_header("Cache-Control","no-store"); self.send_header("Content-Length",str(len(raw))); self.end_headers(); self.wfile.write(raw)
    def authorized(self):
        try: return hmac.compare_digest(self.headers.get("Authorization",""),"Bearer "+self.server.phone.c["health"])
        except TypeError: return False
    def do_GET(self):
        if not self.authorized(): self.respond(403,{}); return
        if self.path!="/health": self.respond(404,{}); return
        p=self.server.phone
        self.respond(200,{"registered":p.registered,"voiceReady":p.voice_ready,"status":p.status,"inCall":p.call is not None})
    def do_POST(self):
        if not self.authorized(): self.respond(403,{}); return
        try:
            size=int(self.headers.get("Content-Length","-1"))
            if not 0<size<=4096: raise ValueError()
            body=json.loads(self.rfile.read(size))
            reply=queue.Queue(maxsize=1)
            self.server.phone.commands.put_nowait((self.path.lstrip("/"),body,reply))
            code,msg=reply.get(timeout=4)
            self.respond(code,{"message":msg})
        except (ValueError,queue.Full,queue.Empty): self.respond(400,{"message":"Command status unknown; check status before retrying"})

def main():
    c=json.loads(sys.stdin.readline(16384))
    stop=threading.Event()
    signal.signal(signal.SIGTERM,lambda *_:stop.set())
    phone=Phone(c)
    server=HTTPServer(("127.0.0.1",8767),Handler); server.phone=phone
    threading.Thread(target=server.serve_forever,daemon=True).start()
    def watch():
        sys.stdin.read(); stop.set()
    threading.Thread(target=watch,daemon=True).start()
    try:
        while not stop.is_set(): phone.tick()
    finally:
        server.shutdown(); server.server_close(); phone.close()

if __name__=="__main__":
    try: main()
    except Exception:
        # No SIP headers, credentials, transcripts or identifiers in logs.
        sys.exit(1)
