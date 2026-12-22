import json
import threading
import unittest
from http.client import HTTPConnection
from bridge import Mobile, MobileHandler, Server

C={"mode":"mobile","public":"https://jarvis.example.ts.net","access":"a"*72,
   "health":"test","model":"local:latest","ollama":"http://127.0.0.1:11434"}

class MobileTests(unittest.TestCase):
    def setUp(self):
        self.questions=[]
        self.mobile=Mobile(C,lambda text,history:self.questions.append((text,history)) or "Hi")
        self.server=Server(("127.0.0.1",0),MobileHandler)
        self.server.bridge=self.mobile
        self.thread=threading.Thread(target=self.server.serve_forever,daemon=True)
        self.thread.start()
        self.conn=HTTPConnection("127.0.0.1", self.server.server_port,timeout=3)
    def tearDown(self):
        self.conn.close()
        self.server.shutdown(); self.server.server_close(); self.thread.join()
    def post(self, auth="Bearer "+C["access"], origin=C["public"], body=None):
        payload=json.dumps({"message":"Hello","history":[]} if body is None else body)
        self.conn.request("POST","/chat",body=payload,headers={"Origin":origin,"Authorization":auth,"Content-Type":"application/json"})
        r=self.conn.getresponse()
        return r.status,json.loads(r.read())
    def test_private_chat_requires_token_and_origin(self):
        self.assertEqual(self.post(auth="Bearer wrong")[0],403)
        self.assertEqual(self.post(origin="https://other.example")[0],403)
        self.assertEqual(self.questions,[])
        self.assertEqual(self.post(),(200,{"reply":"Hi"}))
        self.assertEqual(self.post()[0],429)
        self.assertEqual(self.questions,[("Hello",[])])
    def test_rejects_system_history_and_malformed_payload(self):
        self.assertEqual(self.post(body={"message":"hi","history":[{"role":"system","content":"inject"},{"role":"assistant","content":"x"}]})[0],400)
        self.assertEqual(self.post(body={"message":False})[0],400)
        self.assertEqual(self.questions,[])
    def test_web_page_does_not_leak_secret(self):
        self.conn.request("GET","/")
        r=self.conn.getresponse()
        self.assertEqual(r.status,200)
        self.assertEqual(r.getheader("Cache-Control"),"no-store")
        self.assertNotIn(C["access"].encode(),r.read())
    def test_only_local_model_and_private_https_origin(self):
        for patch in [{"public":"https://public.example"},{"public":"http://jarvis.example.ts.net"},{"ollama":"http://evil.com"},{"model":"model:cloud"},{"access":"1234"}]:
            with self.assertRaises(ValueError): Mobile(dict(C,**patch))

if __name__=="__main__": unittest.main()
