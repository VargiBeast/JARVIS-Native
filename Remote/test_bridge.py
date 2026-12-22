import unittest
from xml.etree import ElementTree
from urllib.parse import urlsplit
from bridge import Bridge, signature, EMPTY

C = {"public":"https://jarvis.example","account":"AC"+"a"*32,"token":"fixture",
     "number":"+12025550100","owner":"+4712345678","pin":"123456",
     "ollama":"http://127.0.0.1:11434","model":"local:latest","health":"test"}
class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.questions=[]
        self.bridge=Bridge(C, self.answer)
        self.fields={"From":C["owner"],"To":C["number"],"AccountSid":C["account"]}
    def answer(self, text, history):
        self.questions.append((text, history))
        return "Answer <&> "+text
    def post(self,path,**fields):
        data=dict(self.fields,**fields)
        return self.bridge.handle(path,data,signature(C["token"],C["public"]+path,data))
    def action(self,body):
        return urlsplit(ElementTree.fromstring(body).find("Gather").attrib["action"]).path
    def test_signature_and_sender(self):
        result=self.bridge.handle("/sms",self.fields,"wrong")
        self.assertEqual(result[0],403)
        self.assertEqual(self.post("/sms",From="+12025550123",MessageSid="SM"+"a"*32)[0],403)
        self.assertEqual(self.post("/sms",AccountSid="AC"+"b"*32)[0],403)
        self.assertEqual(self.questions,[])
    def test_sms_reply_and_no_duplicate(self):
        sid="SM"+"a"*32
        status,body=self.post("/sms",MessageSid=sid,Body="Hello")
        self.assertEqual(status,200)
        self.assertEqual(ElementTree.fromstring(body).findtext("Message"),"Answer <&> Hello")
        self.assertEqual(self.post("/sms",MessageSid=sid,Body="Hello"),(200,EMPTY))
        self.assertEqual(len(self.questions),1)
    def test_incoming_and_outgoing_conversations(self):
        for outgoing in (False, True):
            sid="CA"+("b" if outgoing else "a")*32
            params={"CallSid":sid}
            if outgoing: params.update(From=C["number"],To=C["owner"])
            status,body=self.post("/voice/out" if outgoing else "/voice/in",**params)
            self.assertEqual(status,200)
            pin_path=self.action(body)
            status,body=self.post(pin_path,Digits=C["pin"],**params)
            self.assertEqual(status,200)
            speech_path=self.action(body)
            status,body=self.post(speech_path,SpeechResult="Hello",**params)
            self.assertEqual(status,200); self.assertIn(b"Answer",body)
            self.assertEqual(self.post(speech_path,SpeechResult="Hello",**params)[0],403)
            self.assertEqual(self.post(self.action(body),SpeechResult="goodbye",**params)[0],200)
    def test_wrong_pin_and_replay(self):
        sid="CA"+"c"*32
        _,body=self.post("/voice/in",CallSid=sid)
        self.assertIn(b"Access denied",self.post(self.action(body),CallSid=sid,Digits="000000")[1])
        self.assertIn(b"Hangup",self.post("/voice/in",CallSid=sid)[1])
        self.assertEqual(self.questions,[])
    def test_no_cloud_or_external_local_endpoint(self):
        for patch in [{"model":"qwen:cloud"},{"ollama":"http://localhost.evil.example"},{"public":"http://jarvis.example"},{"public":"https://jarvis.example/path"}]:
            with self.assertRaises(ValueError): Bridge(dict(C,**patch))
if __name__=="__main__": unittest.main()
