import unittest
from sip_core import Access,identity,validate,parse_message,cpim_message,model_tag,installed_model,ollama,LocalAIError,is_callback_request
import json
import tempfile, wave, struct
from pathlib import Path
from sip_core import finalized_recording
import threading
from http.server import HTTPServer,BaseHTTPRequestHandler

C={"user":"jarvis","owner":"owner","password":"fixture","pin":"123456","health":"a"*72,
   "ollama":"http://127.0.0.1:11434","model":"local:latest"}

class Tests(unittest.TestCase):
    def setUp(self):
        self.time=1000
        self.a=Access(C,lambda:self.time)
        self.peer="sip:owner@sip.linphone.org"
    def test_exact_sip_owner(self):
        self.assertEqual(identity('"Owner" <sip:owner@sip.linphone.org>'),"owner")
        self.assertEqual(identity("<sips:owner@SIP.LINPHONE.ORG:5061;transport=tls;gr=urn:uuid:abc>"),"owner")
        for value in ["sip:owner@sip.linphone.org.evil.net","sip:other@sip.linphone.org","sip:owner@sip.linphone.org;foo=bar","<sip:owner@sip.linphone.org> extra","sip:owner@evil.net"]:
            self.assertFalse(self.a.owner(value))
    def test_pin_and_text_session(self):
        self.assertEqual(self.a.message(self.peer,"hi")[0],"reply")
        self.time+=3
        self.assertEqual(self.a.message(self.peer,"PIN 123456")[0],"reply")
        # A message immediately after the PIN must not be silently dropped.
        self.assertEqual(self.a.message(self.peer,"Hello"),("ask","Hello"))
        self.time+=3601
        self.assertEqual(self.a.message(self.peer,"Hello")[0],"reply")
        self.assertEqual(self.a.message("sip:other@sip.linphone.org","PIN 123456"),("reject",None))
    def test_cpim_text_is_not_a_trusted_sender_override(self):
        wrapped=cpim_message("owner","jarvis","Hei, JARVIS!")
        self.assertEqual(parse_message("message/cpim",wrapped,"owner","jarvis"),"Hei, JARVIS!")
        self.assertEqual(parse_message("text/plain; charset=utf-8","hello","owner","jarvis"),"hello")
        self.assertIsNone(parse_message("message/cpim",wrapped,"other","jarvis"))
        self.assertIsNone(parse_message("message/cpim",wrapped,"owner","other"))
        self.assertIsNone(parse_message("message/cpim",wrapped.replace("text/plain","application/lime"),"owner","jarvis"))
        self.assertIsNone(parse_message("multipart/encrypted",wrapped,"owner","jarvis"))
        self.assertIsNone(parse_message("message/cpim","not a CPIM envelope","owner","jarvis"))
    def test_ollama_uses_installed_local_alias_and_reports_failure(self):
        received=[]
        class API(BaseHTTPRequestHandler):
            def log_message(self,*args): pass
            def send_json(self,obj):
                data=json.dumps(obj).encode(); self.send_response(200); self.end_headers(); self.wfile.write(data)
            def do_GET(self):
                self.send_json({"models":[{"name":"local:latest"},{"name":"other:cloud","remote_host":"remote"}]})
            def do_POST(self):
                data=json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                received.append(data); self.send_json({"message":{"content":"Yes, boss."}})
        server=HTTPServer(("127.0.0.1",0),API)
        threading.Thread(target=server.serve_forever,daemon=True).start()
        try:
            c=dict(C,ollama="http://127.0.0.1:"+str(server.server_port),model="local")
            self.assertEqual(model_tag("registry:123/local"),"registry:123/local:latest")
            self.assertEqual(installed_model(c),"local:latest")
            self.assertEqual(ollama(c,"Hi",[]),"Yes, boss.")
            self.assertEqual(received[0]["model"],"local:latest")
            with self.assertRaisesRegex(LocalAIError,"not installed"): installed_model(dict(c,model="missing"))
        finally: server.shutdown(); server.server_close()
    def test_callback_is_explicit_and_pin_gated(self):
        self.assertTrue(is_callback_request("Please call me back!"))
        self.assertFalse(is_callback_request("don't call me"))
        self.assertFalse(is_callback_request("call another person"))
        self.assertEqual(self.a.message(self.peer,"call me")[0],"reply")
        self.assertEqual(self.a.message(self.peer,"PIN 123456")[0],"reply")
        self.assertEqual(self.a.message(self.peer,"call me"),("ask","call me"))
    def test_rate_limit_and_lockout(self):
        for _ in range(5): self.assertFalse(self.a.pin("000000"))
        self.assertFalse(self.a.pin("123456"))
        self.time+=901
        self.assertTrue(self.a.pin("123456"))
    def test_recording_not_read_until_riff_finalized(self):
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/"recorded.wav"
            with wave.open(str(path),"wb") as f:
                f.setparams((1,2,16000,0,"NONE","not compressed"))
                f.writeframes(struct.pack("<h",600)*8000)
            self.assertTrue(finalized_recording(path))
            original=path.read_bytes()
            path.write_bytes(original[:4]+b"\x00\x00\x00\x00"+original[8:])
            self.assertFalse(finalized_recording(path))
            path.write_bytes(original[:-40])
            self.assertFalse(finalized_recording(path))
            path.write_bytes(original)
            self.assertTrue(finalized_recording(path))
    def test_local_only(self):
        for patch in [{"ollama":"http://external.example"},{"model":"qwen:cloud"},{"user":"bad;route=x"},{"owner":"jarvis"},{"pin":"123"}]:
            with self.assertRaises(ValueError): validate(dict(C,**patch))

if __name__=="__main__": unittest.main()
