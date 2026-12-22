"""Smoke-test the real PJSUA2 binding with two local SIP endpoints.
No provider accounts, paid services, or external calls are used."""
import multiprocessing as mp
import os
import socket
import tempfile
import time
import wave
import array
import math
import gc

def endpoint(role, port, peer_port, root, out, go):
    import pjsua2 as pj
    class Account(pj.Account):
        def onIncomingCall(self, prm):
            self.call = Call(self,prm.callId)
            op=pj.CallOpParam(True); op.statusCode=pj.PJSIP_SC_OK; op.opt.audioCount=1; op.opt.videoCount=0
            self.call.answer(op)
        def onInstantMessage(self, prm):
            if prm.msgBody=="fixture hello": out.put("message received")
    class Call(pj.Call):
        def onCallMediaState(self, prm):
            if getattr(self,"audio",None) is not None: return
            try: self.audio=self.getAudioMedia(-1)
            except pj.Error: return
            if role=="caller":
                self.player=pj.AudioMediaPlayer()
                self.player.createPlayer(os.path.join(root,"tone.wav"),pj.PJMEDIA_FILE_NO_LOOP)
                self.player.startTransmit(self.audio)
            else:
                self.recorder=pj.AudioMediaRecorder()
                self.recorder.createRecorder(os.path.join(root,"recorded.wav"))
                self.audio.startTransmit(self.recorder)
            out.put(role+" media")
        def onCallState(self,prm):
            if self.getInfo().state==pj.PJSIP_INV_STATE_CONFIRMED: out.put(role+" connected")
        def clear_media(self):
            if hasattr(self,"player"):
                try: self.player.stopTransmit(self.audio)
                except pj.Error: pass
                self.player=None
            if hasattr(self,"recorder"):
                try: self.audio.stopTransmit(self.recorder)
                except pj.Error: pass
                self.recorder=None
    ep=pj.Endpoint(); ep.libCreate(); cfg=pj.EpConfig()
    cfg.uaConfig.threadCnt=0; cfg.uaConfig.mainThreadOnly=True; cfg.logConfig.level=0; cfg.logConfig.consoleLevel=0
    cfg.medConfig.clockRate=16000; cfg.medConfig.sndClockRate=16000; cfg.medConfig.channelCount=1
    ep.libInit(cfg)
    transport=pj.TransportConfig(); transport.port=port; transport.boundAddress="127.0.0.1"
    ep.transportCreate(pj.PJSIP_TRANSPORT_UDP,transport); ep.libStart(); ep.audDevManager().setNullDev()
    acc=Account(); a=pj.AccountConfig()
    a.idUri="sip:"+role+"@127.0.0.1:"+str(port); a.regConfig.registerOnAdd=False; acc.create(a)
    target="sip:"+("callee" if role=="caller" else "caller")+"@127.0.0.1:"+str(peer_port)
    buddy=None
    out.put(role+" ready")
    deadline=time.monotonic()+18; sent=False
    while time.monotonic()<deadline:
        ep.libHandleEvents(20)
        if role=="caller" and go.is_set() and not sent:
            bc=pj.BuddyConfig(); bc.uri=target; bc.subscribe=False; buddy=pj.Buddy(); buddy.create(acc,bc)
            im=pj.SendInstantMessageParam(); im.contentType="text/plain"; im.content="fixture hello"; buddy.sendInstantMessage(im)
            acc.call=Call(acc); op=pj.CallOpParam(True); op.opt.audioCount=1; op.opt.videoCount=0; acc.call.makeCall(target,op)
            sent=True
        if role=="caller" and sent and time.monotonic()>deadline-7:
            break
    if hasattr(acc,"call"):
        acc.call.clear_media()
        try: acc.call.hangup(pj.CallOpParam())
        except pj.Error: pass
        acc.call=None
    buddy=None; acc=None; gc.collect(); ep.libDestroy()

def port():
    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as s:
        s.bind(("127.0.0.1",0)); return s.getsockname()[1]

if __name__=="__main__":
    ctx=mp.get_context("spawn"); out=ctx.Queue(); go=ctx.Event()
    with tempfile.TemporaryDirectory() as root:
        with wave.open(os.path.join(root,"tone.wav"),"wb") as f:
            f.setparams((1,2,16000,0,"NONE","not compressed"))
            f.writeframes(array.array("h",(int(6000*math.sin(2*math.pi*440*i/16000)) for i in range(64000))).tobytes())
        p1,p2=port(),port()
        while p1==p2: p2=port()
        ps=[ctx.Process(target=endpoint,args=("callee",p2,p1,root,out,go)),ctx.Process(target=endpoint,args=("caller",p1,p2,root,out,go))]
        for p in ps: p.start()
        events=set()
        try:
            while not {"caller ready","callee ready"}<=events: events.add(out.get(timeout=15))
            go.set()
            while not {"message received","caller connected","callee connected","caller media","callee media"}<=events:
                events.add(out.get(timeout=15))
            for p in ps: p.join(25); assert p.exitcode==0,p.exitcode
            with wave.open(os.path.join(root,"recorded.wav"),"rb") as f:
                raw=f.readframes(f.getnframes())
            samples=array.array("h"); samples.frombytes(raw)
            assert len(samples)>16000 and max(abs(x) for x in samples)>300,"No received RTP audio"
            print("Local SIP MESSAGE, call setup and RTP audio verified.")
        finally:
            for p in ps:
                if p.is_alive(): p.terminate()
                p.join()
