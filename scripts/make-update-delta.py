#!/usr/bin/env python3
"""Create a file-level update from two extracted, signed JARVIS apps.
Only regular files and directories are supported; full ZIP is the fallback."""
import hashlib
import json
import os
import pathlib
import shutil
import stat
import sys

def inventory(root):
    result = {}
    for path in sorted(root.rglob("*")):
        rel = path.relative_to(root).as_posix()
        if path.is_symlink():
            raise ValueError("symlink not supported in delta: " + rel)
        if path.is_dir():
            continue
        if not path.is_file():
            raise ValueError("unsupported file: " + rel)
        if sys.platform == "darwin":
            import subprocess
            attrs = subprocess.check_output(["/usr/bin/xattr", "-lx", str(path)])
        else:
            attrs = {key: hashlib.sha256(os.getxattr(path, key)).hexdigest()
                     for key in os.listxattr(path)}
        result[rel] = (hashlib.sha256(path.read_bytes()).hexdigest(),
                       stat.S_IMODE(path.stat().st_mode), attrs)
    return result

def create(old, new, output, base, target):
    before, after = inventory(old), inventory(new)
    removed = sorted(before.keys() - after.keys())
    changed = sorted(k for k in after if before.get(k) != after[k])
    # Don't support file-to-directory transitions or vice versa.
    for path in changed:
        if (old / path).is_dir() or any((old / p).is_file() for p in pathlib.PurePosixPath(path).parents):
            raise ValueError("file/directory transition; use full update")
    output.mkdir()
    overlay = output / "files"
    overlay.mkdir()
    for rel in changed:
        dest = overlay / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        # ditto preserves extended attributes/resource forks on macOS.
        if sys.platform == "darwin":
            import subprocess
            subprocess.run(["/usr/bin/ditto", str(new / rel), str(dest)], check=True)
        else:
            shutil.copy2(new / rel, dest)
    (output / "manifest.json").write_text(json.dumps({
        "base": base, "target": target, "removed": removed, "changed": changed
    }, separators=(",", ":")))
    print(f"Delta: {len(changed)} changed, {len(removed)} removed, {len(after)-len(changed)} unchanged")

if __name__ == "__main__":
    create(*(pathlib.Path(x) for x in sys.argv[1:4]), *sys.argv[4:6])
