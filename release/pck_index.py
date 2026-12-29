"""Describe a standalone Godot 4.8 PCK for byte-identical local reconstruction."""
import base64
import hashlib
import json
import struct


def descriptor(body):
    return dict(hash=hashlib.sha256(body).hexdigest(), size=len(body))


def make_index(pack):
    # Unencrypted PCK v4, relative offsets, no embedded executable.
    magic, version, major, minor, _, flags, base, directory = struct.unpack_from("<4s5IQQ", pack)
    if (magic, version, major, minor, flags) != (b"GDPC", 4, 4, 8, 2):
        raise ValueError("不支持的 PCK 格式")
    count, = struct.unpack_from("<I", pack, directory)
    cursor = directory + 4
    files = []
    for _ in range(count):
        length, = struct.unpack_from("<I", pack, cursor)
        cursor += 4
        name = pack[cursor:cursor + length].rstrip(b"\0").decode()
        cursor += length
        offset, size, _, flags = struct.unpack_from("<QQ16sI", pack, cursor)
        cursor += 36
        if flags or name.startswith("/") or ".." in name.split("/") or ":" in name:
            raise ValueError("不支持的文件条目")
        start = base + offset
        digest = hashlib.sha256(memoryview(pack)[start:start + size]).hexdigest()
        files.append([start, size, name, digest])
    files.sort()
    end = base
    for start, size, _, _ in files:
        if start < end or start + size > directory or any(pack[end:start]):
            raise ValueError("无法重建文件间的填充")
        end = start + size
    if cursor != len(pack) or any(pack[end:directory]):
        raise ValueError("无法重建 PCK 尾部")
    index = dict(files=files, header=base64.b64encode(pack[:base]).decode(),
                 directory=base64.b64encode(pack[directory:]).decode())
    return json.dumps(index, separators=(",", ":")).encode()
