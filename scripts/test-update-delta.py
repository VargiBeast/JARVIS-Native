import importlib.util
import json
import pathlib
import tempfile
import unittest
spec = importlib.util.spec_from_file_location("delta", pathlib.Path(__file__).with_name("make-update-delta.py"))
delta = importlib.util.module_from_spec(spec)
spec.loader.exec_module(delta)
class DeltaTests(unittest.TestCase):
    def test_only_changed_files_and_deletions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            old, new, out = (root / p for p in ("old", "new", "out"))
            old.mkdir(); new.mkdir()
            for name, value in {"same":"stable","changed":"old","deleted":"old"}.items():
                (old/name).write_text(value)
            for name, value in {"same":"stable","changed":"new","added":"new"}.items():
                (new/name).write_text(value)
            delta.create(old,new,out,"1.0.4","1.0.5")
            manifest=json.loads((out/"manifest.json").read_text())
            self.assertEqual(manifest["changed"],["added","changed"])
            self.assertEqual(manifest["removed"],["deleted"])
            self.assertFalse((out/"files"/"same").exists())
            self.assertEqual((out/"files"/"changed").read_text(),"new")
    def test_symlink_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=pathlib.Path(tmp); (root/"evil").symlink_to("/etc/passwd")
            with self.assertRaises(ValueError):
                delta.inventory(root)
if __name__=="__main__": unittest.main()
