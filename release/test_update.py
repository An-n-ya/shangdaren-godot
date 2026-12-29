"""Exercise the real Godot loader offline with a throwaway key and user directory."""
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile

import publish


def test():
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        publish.KEY = root / "test.pem"
        publish.PUB = root / "update.pub"
        publish.openssl("genrsa", "-out", publish.KEY, "2048")
        publish.PUB.write_bytes(publish.openssl("pkey", "-in", publish.KEY, "-pubout"))
        (root / "project.godot").write_text(f'config_version=5\n[application]\nconfig/name="{root.name}"\n')
        shutil.copy("godot/scripts/boot.gd", root)
        shutil.copy("godot/scripts/update_status.gd", root)
        shutil.copy("release/test_update.gd", root)
        for revision in (1, 2):
            body = bytes([revision]) * 219026
            sha = hashlib.sha256(body).hexdigest()
            envelope = publish.sign(dict(channel=publish.CHANNEL, revision=revision,
                                         sdr=dict(hash=sha, size=len(body))))
            (root / f"{revision}.json").write_bytes(envelope)
            (root / f"{sha}.sdr").write_bytes(body)
        subprocess.run(["godot", "--headless", "--path", folder, "--script", "test_update.gd"],
                       check=True, timeout=20)


if __name__ == "__main__":
    test()
