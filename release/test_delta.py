"""End-to-end Godot HTTP tests. Run after ./publish.sh --dry-run."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import tempfile
import threading

import publish
from pck_index import descriptor, make_index


def test(root):
    pack = publish.PACK.read_bytes()
    index = make_index(pack)
    publish.KEY = root / "test.pem"
    publish.PUB = root / "update.pub"
    publish.openssl("genrsa", "-out", publish.KEY, "2048")
    publish.PUB.write_bytes(publish.openssl("pkey", "-in", publish.KEY, "-pubout"))
    manifest = dict(channel=publish.CHANNEL, revision=7, pck=descriptor(pack))
    # Simulate an older local tree with one changed script and one absent file.
    expected = []
    for offset, size, name, _ in json.loads(index)["files"]:
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if name == "scripts/table_view.gdc":
            expected.append((offset, size))
            path.write_bytes(b"old")
        elif name == "scripts/game.gdc":
            expected.append((offset, size))
        elif name != "update.pub":
            path.write_bytes(pack[offset:offset + size])
    assert len(expected) == 2
    # Test key differs from the exported public key, so that file also changes.
    expected.extend((o, n) for o, n, path, _ in json.loads(index)["files"] if path == "update.pub")
    (root / "project.binary").unlink(missing_ok=True)
    expected.extend((o, n) for o, n, path, _ in json.loads(index)["files"] if path == "project.binary")
    (root / "project.godot").write_text(f'config_version=5\n[application]\nconfig/name="{root.name}"\n')
    (root / "status.gd").write_bytes(Path("godot/scripts/update_status.gd").read_bytes())
    (root / "runner.gd").write_text('''extends SceneTree
func _initialize():
    run.call_deferred()
func run():
    var boot = load("res://client.gd").new()
    root.add_child(boot)
    DirAccess.make_dir_recursive_absolute(boot.ROOT)
    boot.directory = DirAccess.open(boot.ROOT)
    for name in boot.directory.get_files():
        boot.directory.remove(name)
    var status = load("res://status.gd").new()
    status.watch(boot, func(_revision): quit(1))
    assert(status.pending == 0)
    await boot._check()
    await create_timer(1.6).timeout
    var data = boot._read("pending")
    var ok = not data.is_empty() and boot._valid(boot.ROOT + data.pck.hash + ".pck", data.pck)
    for name in boot.directory.get_files():
        boot.directory.remove(name)
    if "corrupt_full" in OS.get_cmdline_user_args():
        ok = data.is_empty() and status.pending == 0
    else:
        ok = ok and status.pending == 7
    quit(0 if ok and status.current == 0 else 1)
''')

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            status = 200
            if self.path == "/latest.json":
                data = blob
            elif self.path.endswith(".index"):
                data = index if mode != "bad_index" else bytes(len(index))
            elif "Range" in self.headers:
                start, end = map(int, self.headers["Range"][6:].split("-"))
                ranges.append((start, end - start + 1))
                status = 200 if mode == "ignored" else 206
                data = pack[start:end + 1]
                if mode == "bad_bytes":
                    data = bytes(len(data))
            else:
                full.append(self.path)
                data = bytes(len(pack)) if mode == "corrupt_full" else pack
            self.send_response(status)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        script = Path("godot/scripts/boot.gd").read_text()
        base = next(line for line in script.splitlines() if line.startswith("const BASE"))
        script = script.replace(base, f'const BASE := "http://127.0.0.1:{server.server_port}/"')
        (root / "client.gd").write_text(script.replace("func _ready()", "func disabled_ready()"))
        for mode in ["delta", "bad_index", "ignored", "bad_bytes", "legacy", "corrupt_full"]:
            ranges, full = [], []
            blob = publish.sign(manifest if mode in ("legacy", "corrupt_full") else dict(manifest, index=descriptor(index)))
            subprocess.run(["godot", "--headless", "--path", root, "--script", "runner.gd", "--", mode],
                           check=True, timeout=30)
            if mode == "delta":
                assert not full and ranges == sorted(expected), ranges
            else:
                assert len(full) == 1, (mode, full)
            print("PASS", mode, len(ranges), "ranges,", len(full), "full downloads")
        server.shutdown()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        test(Path(directory))
