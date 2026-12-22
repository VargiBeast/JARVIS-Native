import unittest
from sip_core import Access,identity,validate

C={"user":"jarvis","owner":"owner","password":"fixture","pin":"123456","health":"a"*72,
   "ollama":"http://127.0.0.1:11434","model":"local:latest"}

class Tests(unittest.TestCase):
    def setUp(self):
        self.time=1000
        self.a=Access(C,lambda:self.time)
        self.peer="sip:owner@sip.linphone.org"
    def test_exact_sip_owner(self):
        self.assertEqual(identity('"Owner" <sip:owner@sip.linphone.org>'),"owner")
        for value in ["sip:owner@sip.linphone.org.evil.net","sip:other@sip.linphone.org","sip:owner@sip.linphone.org;foo=bar","<sip:owner@sip.linphone.org> extra","sip:owner@evil.net"]:
            self.assertFalse(self.a.owner(value))
    def test_pin_and_text_session(self):
        self.assertEqual(self.a.message(self.peer,"hi")[0],"reply")
        self.time+=3
        self.assertEqual(self.a.message(self.peer,"PIN 123456")[0],"reply")
        self.time+=3
        self.assertEqual(self.a.message(self.peer,"Hello"),("ask","Hello"))
        self.time+=3601
        self.assertEqual(self.a.message(self.peer,"Hello")[0],"reply")
        self.assertEqual(self.a.message("sip:other@sip.linphone.org","PIN 123456"),("reject",None))
    def test_rate_limit_and_lockout(self):
        for _ in range(5): self.assertFalse(self.a.pin("000000"))
        self.assertFalse(self.a.pin("123456"))
        self.time+=901
        self.assertTrue(self.a.pin("123456"))
    def test_local_only(self):
        for patch in [{"ollama":"http://external.example"},{"model":"qwen:cloud"},{"user":"bad;route=x"},{"owner":"jarvis"},{"pin":"123"}]:
            with self.assertRaises(ValueError): validate(dict(C,**patch))

if __name__=="__main__": unittest.main()
