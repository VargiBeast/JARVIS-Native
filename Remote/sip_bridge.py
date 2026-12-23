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
from sip_core import (Access, DOMAIN, LocalAIError, clean, cpim_message, installed_model,
                      is_callback_request, mime_type, ollama, parse_message, speech_ready, synthesize, transcribe, voice_present, finalized_recording)
import pjsua2 as pj

def uri(user): return "sip:" + user + "@" + DOMAIN

class Talk(pj.Call):
    def __init__(self, owner, call_id=pj.PJSUA_INVALID_ID):
        super().__init__(owner.account, call_id)
        self.owner=owner; self.phase="connecting"; self.start=time.monotonic()
        self.media=None; self.recorder=None; self.player=None; self.future=None
        self.path=None; self.deadline=0; self.digits=""; self.turns=0
        self.history=[]; self.next_phase=""; self.heard=False; self.last_voice=0; self.last_check=0
        self.confirmed=False; self.pin_allowed=False; self.pin_complete=None; self.failure=None
        self.media_index=None; self.next_stats=0

    def onCallState(self, prm):
        info=self.getInfo()
        if info.state == pj.PJSIP_INV_STATE_DISCONNECTED:
            self.phase="ended"; self.owner.call_status=self.failure or "Call ended (SIP " + str(info.lastStatusCode) + ")"
        elif info.state == pj.PJSIP_INV_STATE_CONFIRMED:
            self.confirmed=True; self.pin_allowed=True
            self.owner.call_status="Call connected; negotiating audio"
            self.begin_media()
        elif info.state == pj.PJSIP_INV_STATE_EARLY:
            self.owner.call_status="SIP call ringing or connecting"

    def onCallMediaState(self, prm):
        self.begin_media()

    def begin_media(self):
        if self.phase!="connecting" or self.getInfo().state!=pj.PJSIP_INV_STATE_CONFIRMED: return
        try:
            # An INVITE can be confirmed before ICE/SRTP audio is active.
            info=self.getInfo()
            stream=next((m for m in info.media if m.type==pj.PJMEDIA_TYPE_AUDIO and m.status==pj.PJSUA_CALL_MEDIA_ACTIVE),None)
            if stream is None: return
            self.media_index=stream.index
            self.media=self.getAudioMedia(self.media_index)
        except pj.Error:
            return
        self.owner.audio_status="Audio stream active; preparing greeting"
        self.owner.call_status="Audio connected; playing PIN prompt"
        self.speak("Hello, this is JARVIS. Enter your access PIN using your keypad.", "pin")

    def onDtmfDigit(self, prm):
        if self.pin_allowed and self.pin_complete is None and prm.digit in "0123456789" and len(prm.digit)==1:
            self.digits+=prm.digit
            if len(self.digits)>=len(self.owner.c["pin"]):
                self.pin_complete=self.owner.access.pin(self.digits)
                self.digits=""; self.pin_allowed=False
                if self.phase=="pin": self.finish_pin()
        elif self.phase=="record" and prm.digit=="#":
            self.finish_recording()

    def finish_pin(self):
        if self.pin_complete is None: return
        self.pin_allowed=False
        if not self.pin_complete:
            self.owner.call_status="PIN denied"
            self.speak("Access denied.", "hangup"); return
        if not self.owner.voice_ready:
            self.owner.call_status="PIN accepted; Whisper not installed"
            self.speak("Your call is connected. Speech recognition is not configured. Open JARVIS phone settings on your Mac to install Whisper.", "hangup"); return
        self.owner.call_status="PIN accepted; speaking prompt"
        self.speak("At your service. Speak after this message. Press pound when finished, or wait for a pause.", "record")

    def fail(self,reason):
        self.failure=reason; self.owner.call_status=reason
        self.hangup()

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
        self.phase="record"; self.deadline=time.monotonic()+20
        self.owner.call_status="Listening for your voice"
        self.heard=False; self.last_voice=0; self.last_check=0

    def finish_recording(self):
        if self.phase!="record": return
        self.drop_media()
        # Recorder teardown is asynchronous in PJSIP 2.17. Do not run
        # Whisper against a WAV whose RIFF length is still a placeholder.
        self.phase="finalizing"; self.deadline=time.monotonic()+3
        self.owner.call_status="Finalizing received audio"

    def recognize_recording(self):
        if not self.heard and not voice_present(self.path):
            self.speak("I did not hear speech. Please try again.", "record")
            self.turns+=1; return
        self.phase="thinking"; self.turns+=1
        self.owner.call_status="Recognizing speech and generating reply"
        self.future=self.owner.pool.submit(self.generate_reply,self.path,list(self.history))

    def generate_reply(self,path,history):
        try:
            text=transcribe(self.owner.c,path)
            if not text: return "","I didn't catch that. Please try again."
            if text.lower().strip(".!? ") in ("goodbye","hang up","stop"): return text,None
            return text,ollama(self.owner.c,text,history)
        except LocalAIError as error:
            return "",str(error)
        except Exception:
            return "","Local speech recognition failed. Check Whisper on your Mac."

    def tick(self):
        now=time.monotonic()
        if self.phase in ("ended","closing"): return
        if now-self.start>900 or (self.phase=="connecting" and now-self.start>50):
            self.fail("Call timed out before audio was ready" if self.phase=="connecting" else "Call duration limit reached"); return
        if self.phase=="connecting" and self.confirmed:
            self.begin_media()
        if self.media_index is not None and now>=self.next_stats:
            self.next_stats=now+1
            try:
                stats=self.getStreamStat(self.media_index)
                rtcp=stats.rtcp
                self.owner.audio_status="RTP sent "+str(rtcp.txStat.pkt)+" · received "+str(rtcp.rxStat.pkt)
            except (pj.Error,AttributeError):
                self.owner.audio_status="Audio active; RTP counters unavailable"
        if self.phase in ("synth","thinking") and self.future.done():
            mode=self.phase; future=self.future; self.future=None
            try: result=future.result()
            except Exception: self.fail("System speech synthesis failed" if mode=="synth" else "Local AI or recognition failed"); return
            if mode=="synth":
                self.player=pj.AudioMediaPlayer()
                self.player.createPlayer(self.path,pj.PJMEDIA_FILE_NO_LOOP)
                self.player.startTransmit(self.media)
                self.phase="play"; self.deadline=now+result+0.35
                self.owner.call_status="Playing speech to the phone"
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
                self.phase="pin"; self.deadline=now+45
                self.owner.call_status="Waiting for keypad PIN"
                self.finish_pin()
            elif self.next_phase=="hangup": self.hangup()
            else: self.begin_recording()
        elif self.phase=="pin" and now>=self.deadline: self.fail("No complete keypad PIN received")
        elif self.phase=="finalizing":
            if finalized_recording(self.path):
                self.recognize_recording()
            elif now>=self.deadline:
                self.owner.call_status="Received audio could not be finalized"
                self.turns+=1
                self.speak("The audio recording could not be finalized. Please try again.", "record")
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
            busy=self.owner.call is not None
            if not allowed or busy:
                op=pj.CallOpParam(); op.statusCode=pj.PJSIP_SC_BUSY_HERE if allowed else pj.PJSIP_SC_DECLINE
                # Hold rejected object until the DISCONNECTED callback.
                call.failure="Incoming call rejected: busy" if allowed else "Incoming call rejected: check approved account or PIN lockout"
                self.owner.call_status=call.failure
                self.owner.rejected.append(call); pj.Call.answer(call,op); return
            self.owner.call=call; self.owner.audio_status="Waiting for audio negotiation"
            op=pj.CallOpParam(True); op.statusCode=pj.PJSIP_SC_OK
            op.opt.audioCount=1; op.opt.videoCount=0
            pj.Call.answer(call,op)
            self.owner.call_status="Authorized incoming SIP call; awaiting audio"
        except pj.Error:
            self.owner.call_status="Incoming SIP call could not be accepted"
            if self.owner.call is call: call.fail(self.owner.call_status)
    def onInstantMessage(self,prm):
        p=self.owner
        if not p.registered: return
        if not p.access.owner(prm.fromUri):
            p.message_status="Incoming message rejected: sender is not approved"; return
        kind=mime_type(prm.contentType)
        body=parse_message(kind,prm.msgBody,p.c["owner"],p.c["user"])
        if body is None:
            if kind not in ("application/im-iscomposing+xml","message/imdn+xml"):
                p.message_status="Unsupported message format; use basic one-to-one SIP text chat"
            return
        p.message_format=kind
        p.message_status="Approved account message received"
        mode,body=p.access.message(prm.fromUri,body)
        if mode=="reject":
            p.message_status="Message rejected: PIN lockout or empty message"; return
        if mode=="reply":
            p.send(body,kind)
        elif mode=="ask":
            if is_callback_request(body):
                code,result=p.command("call",{})
                p.send(result,kind)
                return
            if p.message_future is not None:
                p.send("JARVIS is busy. Please try again.",kind); return
            p.message_text=body; p.reply_format=kind
            p.ai_status="Generating a local reply"
            p.send("Working on your message…",kind)
            p.message_future=p.pool.submit(ollama,p.c,body,list(p.history))
    def onInstantMessageStatus(self,prm):
        self.owner.delivery_status="SIP service accepted message" if 200<=int(prm.code)<300 else "Message failed (SIP "+str(prm.code)+")"


class Phone:
    def __init__(self,c,*,loopback=None):
        self.c=c; self.access=Access(c); self.registered=False; self.call=None; self.rejected=[]
        self.voice_ready=speech_ready(c)
        self.message_status="Waiting for an approved message"; self.delivery_status="No message sent"
        self.call_status="No call"; self.audio_status="No audio stream"; self.ai_status="Checking local Ollama"; self.message_format="text/plain"; self.reply_format="text/plain"
        self.tmp=tempfile.TemporaryDirectory(prefix="jarvis-sip-")
        os.chmod(self.tmp.name,0o700)
        self.pool=ThreadPoolExecutor(max_workers=3)
        self.ai_check=self.pool.submit(installed_model,c); self.next_ai_check=0; self.next_voice_check=0
        self.message_future=None; self.message_text=""; self.history=[]
        self.status="Connecting to Linphone"
        self.commands=queue.Queue(maxsize=8); self.last_call=-1e9
        self.ep=pj.Endpoint(); self.ep.libCreate()
        config=pj.EpConfig()
        config.uaConfig.threadCnt=0; config.uaConfig.mainThreadOnly=True
        config.uaConfig.maxCalls=4
        if loopback is None: config.uaConfig.stunServer.append("stun.linphone.org:3478")
        config.logConfig.level=0; config.logConfig.consoleLevel=0; config.logConfig.msgLogging=False
        config.medConfig.clockRate=16000; config.medConfig.sndClockRate=16000
        config.medConfig.channelCount=1
        self.ep.libInit(config)
        transport=pj.TransportConfig(); transport.port=loopback[0] if loopback else 0
        if loopback is None:
            transport.tlsConfig.verifyServer=True
            transport.tlsConfig.CaListFile=ssl.get_default_verify_paths().cafile or "/etc/ssl/cert.pem"
            tid=self.ep.transportCreate(pj.PJSIP_TRANSPORT_TLS,transport)
        else:
            # Only directly injected by the in-process test harness, never read
            # from user config. Production always uses TLS and mandatory SRTP.
            transport.boundAddress="127.0.0.1"
            tid=self.ep.transportCreate(pj.PJSIP_TRANSPORT_UDP,transport)
        self.ep.libStart()
        self.ep.audDevManager().setNullDev()
        account=pj.AccountConfig()
        account.idUri=uri(c["user"])
        account.sipConfig.transportId=tid
        if loopback is None:
            account.regConfig.registrarUri="sip:"+DOMAIN+";transport=tls"
            account.sipConfig.proxies.append("sip:"+DOMAIN+";transport=tls;lr")
            account.sipConfig.authCreds.append(pj.AuthCredInfo("digest","*",c["user"],0,c["password"]))
            account.natConfig.iceEnabled=True
            account.natConfig.sipOutboundUse=1
            account.mediaConfig.srtpUse=pj.PJMEDIA_SRTP_MANDATORY
            account.mediaConfig.srtpSecureSignaling=1
            self.destination=uri(c["owner"])+";transport=tls"
        else:
            account.regConfig.registerOnAdd=False
            self.destination="sip:"+c["owner"]+"@127.0.0.1:"+str(loopback[1])
        self.account=Account(self); self.account.create(account)
        if loopback: self.registered=True
        buddy_config=pj.BuddyConfig(); buddy_config.uri=self.destination; buddy_config.subscribe=False
        self.buddy=pj.Buddy(); self.buddy.create(self.account,buddy_config)

    def note(self,status): self.status=status
    def send(self,text,kind=None):
        kind=kind or self.message_format
        param=pj.SendInstantMessageParam()
        param.contentType="message/cpim" if kind=="message/cpim" else "text/plain"
        param.content=cpim_message(self.c["user"],self.c["owner"],text) if kind=="message/cpim" else clean(text,480)
        try:
            self.buddy.sendInstantMessage(param)
            self.delivery_status="Message submitted; awaiting SIP result"
        except pj.Error:
            self.delivery_status="SIP message could not be sent"; return False
        return True
    def command(self,name,body):
        if name=="hangup":
            if self.call: self.call.hangup()
            return 200,"Hang-up requested"
        if not self.registered: return 409,"Linphone is not registered"
        if name=="call":
            if self.call or time.monotonic()-self.last_call<10: return 409,"Call already active or requested recently"
            if self.access.locked(): return 409,"PIN access temporarily locked"
            self.call=Talk(self); self.audio_status="Waiting for audio negotiation"
            try:
                op=pj.CallOpParam(True); op.opt.audioCount=1; op.opt.videoCount=0
                self.call_status="Requesting outgoing SIP call"
                self.call.makeCall(self.destination,op)
                self.last_call=time.monotonic()
                return 200,"SIP call requested; wait for the phone to ring"
            except pj.Error: self.call=None; self.call_status="SIP call could not be requested"; return 500,self.call_status
        if name=="message":
            if not isinstance(body,dict) or not isinstance(body.get("text"),str) or not clean(body["text"],480): return 400,"Enter a message"
            return (200,"Message submitted; delivery not confirmed") if self.send(body["text"]) else (500,"SIP message could not be submitted")
        return 404,"Unknown command"
    def tick(self):
        self.ep.libHandleEvents(20)
        now=time.monotonic()
        if now>=self.next_voice_check:
            self.voice_ready=speech_ready(self.c); self.next_voice_check=now+2
        if self.ai_check is not None and self.ai_check.done():
            try: self.ai_check.result(); self.ai_status="Local Ollama model ready" if self.message_future is None else self.ai_status
            except LocalAIError as e: self.ai_status=str(e)
            except Exception: self.ai_status="Local Ollama check failed"
            self.ai_check=None; self.next_ai_check=now+30
        if self.ai_check is None and self.message_future is None and now>=self.next_ai_check:
            self.ai_check=self.pool.submit(installed_model,self.c)
        if self.call:
            if self.call.phase=="ended":
                self.call.close(); self.call=None
            else:
                try: self.call.tick()
                except Exception: self.call.fail("Voice media error: check SRTP and network audio")
        self.rejected=[c for c in self.rejected if c.phase!="ended"]
        if self.message_future is not None and self.message_future.done():
            try:
                result=self.message_future.result(); self.ai_status="Local reply generated"
                self.history=(self.history+[{"role":"user","content":self.message_text},{"role":"assistant","content":result}])[-6:]
            except LocalAIError as error: result=str(error); self.ai_status=result
            except Exception: result="Local Ollama unavailable."; self.ai_status=result
            self.message_future=None; self.send(result,self.reply_format)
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
        self.respond(200,{"registered":p.registered,"voiceReady":p.voice_ready,"status":p.status,"inCall":p.call is not None,
                          "messageStatus":p.message_status,"deliveryStatus":p.delivery_status,"callStatus":p.call_status,"audioStatus":p.audio_status,"aiStatus":p.ai_status})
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
    port=int(c.get("control_port","8767"))
    if not 1024<=port<=65535: raise ValueError("Invalid control port")
    server=HTTPServer(("127.0.0.1",port),Handler); server.phone=phone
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
