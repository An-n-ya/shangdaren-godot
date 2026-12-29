"""Publish immutable objects before switching the signed pointer."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import struct
import tempfile
import time

import requests
from pck_index import descriptor, make_index
from qcloud_cos import CosConfig, CosS3Client, CosServiceError

CHANNEL = "shangdaren/v1"
KEY = Path.home() / ".config/shangdaren/update.pem"
PUB = Path("godot/update.pub")
PACK = Path("build/game.pck")
MODEL = Path("godot/models/family.sdr")


def openssl(*args, data=b""):
    return subprocess.check_output(["openssl", *args], input=data)


def sign(data):
    body = json.dumps(data, sort_keys=True, separators=(",", ":")).encode()
    sig = openssl("dgst", "-sha256", "-sign", KEY, data=body)
    return json.dumps(dict(payload=body.decode(), signature=base64.b64encode(sig).decode())).encode()


def verify(blob):
    envelope = json.loads(blob)
    body = envelope["payload"].encode()
    with tempfile.NamedTemporaryFile() as f:
        f.write(base64.b64decode(envelope["signature"], validate=True))
        f.flush()
        openssl("dgst", "-sha256", "-verify", PUB, "-signature", f.name, data=body)
    data = json.loads(body)
    if data["channel"] != CHANNEL:
        raise ValueError("频道不一致")
    return data


def build(ai):
    if ai:
        data = MODEL.read_bytes()
        if (len(data) != 219026 or data[:4] != b"SDR1"
                or hashlib.sha256(data[:-32]).digest() != data[-32:]):
            raise ValueError("模型校验失败")
        return data
    for options in [["--editor", "--import"], ["--export-pack", "Android", PACK.resolve()]]:
        run = subprocess.run(["godot", "--headless", "--path", "godot", *options],
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        Path("build/export.log").write_bytes(run.stdout)
        if run.returncode or b"ERROR:" in run.stdout:
            raise SystemExit("导出失败，见 build/export.log")
    if not 0 < PACK.stat().st_size <= 160 * 1024**2:
        raise ValueError("包大小异常")
    return PACK.read_bytes()


class Store:
    def __init__(self):
        env = os.environ
        self.bucket = env["COS_BUCKET"]
        self.base = f'https://{self.bucket}.cos.{env["COS_REGION"]}.myqcloud.com/{CHANNEL}/'
        if self.base not in Path("godot/scripts/boot.gd").read_text():
            raise SystemExit("目标桶和客户端地址不一致")
        self.client = CosS3Client(CosConfig(Region=env["COS_REGION"], Scheme="https",
                                           SecretId=env["COS_SECRET_ID"], SecretKey=env["COS_SECRET_KEY"]))

    def current(self):
        try:
            resp = self.client.get_object(Bucket=self.bucket, Key=f"{CHANNEL}/latest.json")
        except CosServiceError as exc:
            if exc.get_error_code() == "NoSuchKey":
                return {}
            raise
        return verify(resp["Body"].get_raw_stream().read())

    def put(self, name, body):
        latest = name == "latest.json"
        self.client.put_object(Bucket=self.bucket, Key=f"{CHANNEL}/{name}", Body=body,
                               EnableMD5=True, CacheControl="no-store" if latest else "max-age=31536000",
                               ContentType="application/json" if latest else "application/octet-stream")
        # 手机不带凭证，发布前确认可以匿名访问。
        response = requests.request("GET" if latest else "HEAD", self.base + name, timeout=30)
        response.raise_for_status()
        if int(response.headers["Content-Length"]) != len(body) or (latest and response.content != body):
            raise ValueError("公网校验失败")


def main():
    parser = argparse.ArgumentParser()
    options = parser.add_mutually_exclusive_group()
    options.add_argument("--full", action="store_true", help="仅发布全量包")
    options.add_argument("--ai", action="store_true")
    options.add_argument("--rollback", action="store_true")
    options.add_argument("--builtin", action="store_true")
    options.add_argument("--status", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.status:
        print(json.dumps(Store().current(), indent=2))
        return
    if openssl("pkey", "-in", KEY, "-pubout") != PUB.read_bytes():
        raise SystemExit("签名密钥不匹配")
    store = None if args.dry_run else Store()
    current = store.current() if store else {}
    previous = {k: current[k] for k in ("pck", "sdr", "index") if k in current}
    if args.rollback:
        if "previous" not in current:
            raise SystemExit("暂无上一版")
        content = current["previous"]
    elif args.builtin:
        content = {}
    else:
        ext = "sdr" if args.ai else "pck"
        body = build(args.ai)
        # 完整游戏包已经内置本次模型，清除旧的独立覆盖。
        content = previous.copy() if args.ai else {}
        content[ext] = descriptor(body)
        if store and content[ext] != previous.get(ext):
            store.put(f"{content[ext]['hash']}.{ext}", body)
        if not args.ai and not args.full:
            try:
                index = make_index(body)
                if len(index) > min(2 * 1024**2, len(body)):
                    raise ValueError("索引过大")
            except (ValueError, struct.error) as exc:
                print(f"仅发布全量包，{exc}")
            else:
                content["index"] = descriptor(index)
                if store:
                    store.put(content["index"]["hash"] + ".index", index)
                else:
                    Path("build/game.index").write_bytes(index)
    revision = max(int(time.time()), current.get("revision", 0) + 1)
    blob = sign(dict(channel=CHANNEL, revision=revision, previous=previous, **content))
    print(verify(blob))
    if store:
        if current != store.current():
            raise SystemExit("发布期间版本已变化，请重试")
        store.put("latest.json", blob)
    else:
        Path("build/latest.json").write_bytes(blob)


if __name__ == "__main__":
    main()
