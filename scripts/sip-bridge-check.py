"""Exercise actual JARVIS Phone/Account/Talk callbacks against a real local SIP peer.
Recognition/synthesis/LLM are deterministic fixtures; real signaling, CPIM, DTMF
and RTP run through PJSUA2. No credentials or public provider are needed."""
import array
import gc
import math
import multiprocessing as mp
import os
import queue
import socket
import sys
import tempfile
import time
import wave

ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0,os.path.join(ROOT,"Remote"))

def tone(path,seconds=2):
    with wave.open(path,"wb") as f:
        f.setparams((1,2,16000,0,"NONE","not compressed"))
        f.writeframes(array.array("h",(int(7000*math.sin(2*math.pi*440*i/16000)) for i in range(int(seconds*16000)))).tobytes())

def audio_received(path):
    with wave.open(path,"rb") as f:
        raw=f.readframes(f.getnframes())
    samples=array.array("h"); samples.frombytes(raw)
    return len(samples)>4000 and max(abs(x) for x in samples)>300

def jarvis_worker(port,peer,events,commands,stop):
    import sip_bridge as bridge
    def speak(text,path):
        tone(path,1.5 if "access PIN" in text else 0.5)
        events.put(("synth",text))
        return 1.5 if "access PIN" in text else 0.5
    def transcribe(_c,path):
        try:
            assert audio_received(path),"No incoming speech RTP on the actual bridge"
        except Exception as error:
            events.put(("audio fixture error",str(error)))
            raise
        events.put(("recognized","voice question")); return "voice question"
    bridge.synthesize=speak; bridge.transcribe=transcribe
    bridge.speech_ready=lambda c: True
    bridge.installed_model=lambda c: "fixture:latest"
    bridge.ollama=lambda c,text,history: "SIP fixture reply to "+text
    c={"user":"jarvis","owner":"owner","password":"fixture","pin":"123456","health":"a"*72,
       "ollama":"http://127.0.0.1:11434","model":"fixture:latest"}
    phone=bridge.Phone(c,loopback=(port,peer))
    last=None
    try:
        events.put(("ready","jarvis"))
        while not stop.is_set():
            phone.tick()
            state=phone.call_status
            if state!=last: events.put(("call",state)); last=state
            try: name=commands.get_nowait()
            except queue.Empty: continue
            events.put(("command",phone.command(name,{})))
    finally: phone.close()

def port():
    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as s:
        s.bind(("127.0.0.1",0)); return s.getsockname()[1]

def main():
    import pjsua2 as pj
    from sip_core import cpim_message,parse_message,finalized_recording
    a,b=port(),port()
    while a==b: b=port()
    ctx=mp.get_context("spawn"); events=ctx.Queue(); commands=ctx.Queue(); stop=ctx.Event()
    proc=ctx.Process(target=jarvis_worker,args=(a,b,events,commands,stop)); proc.start()
    with tempfile.TemporaryDirectory() as root:
        tone_path=os.path.join(root,"tone.wav"); recorded=os.path.join(root,"recorded.wav"); tone(tone_path,5)
        replies=[]; seen=[]
        class Call(pj.Call):
            def __init__(self,account,call_id=pj.PJSUA_INVALID_ID):
                super().__init__(account,call_id)
                self.connected=False; self.ended=False; self.audio=None; self.player=None; self.recorder=None
            def onCallState(self,prm):
                info=self.getInfo()
                if info.state==pj.PJSIP_INV_STATE_CONFIRMED: self.connected=True
                if info.state==pj.PJSIP_INV_STATE_DISCONNECTED: self.ended=True
            def onCallMediaState(self,prm):
                if self.audio is not None: return
                try: self.audio=self.getAudioMedia(-1)
                except pj.Error: return
                self.recorder=pj.AudioMediaRecorder(); self.recorder.createRecorder(recorded)
                self.audio.startTransmit(self.recorder)
            def speak(self):
                # The test peer speaks only after the actual PIN prompt,
                # rather than sending a tone while JARVIS is greeting it.
                self.player=pj.AudioMediaPlayer(); self.player.createPlayer(tone_path,pj.PJMEDIA_FILE_NO_LOOP)
                self.player.startTransmit(self.audio)
            def release_audio(self):
                if self.player:
                    try: self.player.stopTransmit(self.audio)
                    except pj.Error: pass
                    self.player=None
                if self.recorder:
                    try: self.audio.stopTransmit(self.recorder)
                    except pj.Error: pass
                    self.recorder=None
        class Peer(pj.Account):
            def __init__(self): super().__init__(); self.call=None
            def onInstantMessage(self,prm):
                text=parse_message(prm.contentType,prm.msgBody,"jarvis","owner")
                if text: replies.append(text)
            def onIncomingCall(self,prm):
                self.call=Call(self,prm.callId)
                op=pj.CallOpParam(True); op.statusCode=pj.PJSIP_SC_OK
                op.opt.audioCount=1; op.opt.videoCount=0; self.call.answer(op)
        ep=pj.Endpoint(); ep.libCreate(); cfg=pj.EpConfig()
        cfg.uaConfig.threadCnt=0; cfg.uaConfig.mainThreadOnly=True
        cfg.logConfig.level=0; cfg.logConfig.consoleLevel=0
        cfg.medConfig.clockRate=16000; cfg.medConfig.sndClockRate=16000; cfg.medConfig.channelCount=1
        ep.libInit(cfg); transport=pj.TransportConfig(); transport.port=b; transport.boundAddress="127.0.0.1"
        ep.transportCreate(pj.PJSIP_TRANSPORT_UDP,transport); ep.libStart(); ep.audDevManager().setNullDev()
        peer=Peer(); ac=pj.AccountConfig(); ac.idUri="sip:owner@sip.linphone.org"; ac.regConfig.registerOnAdd=False; peer.create(ac)
        target="sip:jarvis@127.0.0.1:"+str(a)
        bc=pj.BuddyConfig(); bc.uri=target; bc.subscribe=False; buddy=pj.Buddy(); buddy.create(peer,bc)
        def pump():
            ep.libHandleEvents(20)
            while True:
                try: seen.append(events.get_nowait())
                except queue.Empty: break
        def until(condition,description,timeout=18):
            deadline=time.monotonic()+timeout
            while not condition() and time.monotonic()<deadline:
                pump()
                assert proc.is_alive(),"Actual bridge exited"
            assert condition(),description+"; events="+repr(seen[-15:])+" replies="+repr(replies[-5:])
        def send(text,cpim=False):
            p=pj.SendInstantMessageParam(); p.contentType="message/cpim" if cpim else "text/plain"
            p.content=cpim_message("owner","jarvis",text) if cpim else text; buddy.sendInstantMessage(p)
        try:
            until(lambda:("ready","jarvis") in seen,"JARVIS peer did not start")
            send("hello")
            until(lambda:any("Send PIN" in x for x in replies),"Plain message challenge missing")
            send("PIN 123456",True)
            until(lambda:any("Access confirmed" in x for x in replies),"CPIM PIN confirmation missing")
            send("hello",True)
            until(lambda:any("SIP fixture reply to hello" in x for x in replies),"CPIM response missing")
            peer.call=Call(peer); op=pj.CallOpParam(True); op.opt.audioCount=1; op.opt.videoCount=0
            peer.call.makeCall(target,op)
            until(lambda:peer.call.connected and peer.call.audio is not None,"Incoming call not connected")
            until(lambda:any(k=="synth" and "access PIN" in v for k,v in seen),"PIN prompt not synthesized")
            peer.call.dialDtmf("123456") # intentionally enter during prompt
            until(lambda:("call","Listening for your voice") in seen,"PIN not accepted or media not recording",25)
            peer.call.speak()
            started=time.monotonic()
            until(lambda:time.monotonic()-started>2,"Wait for real RTP recording")
            peer.call.dialDtmf("#")
            until(lambda:("recognized","voice question") in seen,"Actual bridge did not transcribe received audio")
            until(lambda:("synth","SIP fixture reply to voice question") in seen,"Spoken response not synthesized")
            started=time.monotonic(); until(lambda:time.monotonic()-started>2,"Wait for reply playback")
            peer.call.release_audio()
            until(lambda:finalized_recording(recorded),"Peer WAV did not finalize",5)
            assert audio_received(recorded),"No speech RTP received from the actual bridge"
            peer.call.hangup(pj.CallOpParam())
            until(lambda:peer.call.ended,"Call did not disconnect")
            peer.call=None
            until(lambda:any(k=="call" and "Call ended" in v for k,v in seen),"Bridge did not release call")
            started=time.monotonic(); until(lambda:time.monotonic()-started>1,"Wait for bridge cleanup")
            send("call me back",True)
            until(lambda:peer.call is not None and peer.call.connected,"Authorized message callback did not connect")
            commands.put("hangup")
            until(lambda:peer.call.ended,"Outgoing call did not hang up")
            print("Actual JARVIS SIP bridge: basic message, CPIM PIN and reply, incoming call, early keypad PIN, two-way RTP, voice reply, outgoing call and hangup verified.")
        finally:
            if peer.call:
                peer.call.release_audio()
                try: peer.call.hangup(pj.CallOpParam())
                except pj.Error: pass
                peer.call=None
            buddy=None; peer=None; gc.collect(); ep.libDestroy()
            stop.set(); proc.join(12)
            if proc.is_alive(): proc.terminate(); proc.join()
    assert proc.exitcode==0,proc.exitcode

if __name__=="__main__": main()
