#!/usr/bin/env python3
"""Envelope encryption in ~40 lines: what S3, EBS and RDS do for you behind the scenes.

encrypt: KMS GenerateDataKey -> encrypt the file locally with AES-256-GCM -> store
         {encrypted data key, nonce, ciphertext} in <file>.enc.json -> forget the plaintext key.
decrypt: KMS Decrypt(encrypted data key) -> decrypt the file locally.

Usage:
  python3 envelope_demo.py encrypt --key-id alias/shopfast-lab111 --in invoice.pdf
  python3 envelope_demo.py decrypt --in invoice.pdf.enc.json --out invoice-copy.pdf
  python3 envelope_demo.py selftest             # offline: a fake in-memory "KMS" (no AWS calls)
Needs: pip install cryptography (and boto3 for encrypt/decrypt).
For real apps use the AWS Encryption SDK: it adds data key caching and a standard message format.
"""
import argparse
import base64
import json
import os
import sys

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

CONTEXT = {"app": "shopfast", "purpose": "envelope-demo"}  # bound to the data key, checked on decrypt


class LocalKms:
    """Pretend KMS for offline runs. The 'master key' lives only in memory, like an HSM."""

    def __init__(self):
        self.master = AESGCM.generate_key(bit_length=256)

    def generate_data_key(self, KeyId, KeySpec, EncryptionContext):
        dk = AESGCM.generate_key(bit_length=256)
        nonce = os.urandom(12)
        aad = json.dumps(EncryptionContext, sort_keys=True).encode()
        return {"Plaintext": dk, "CiphertextBlob": nonce + AESGCM(self.master).encrypt(nonce, dk, aad), "KeyId": KeyId}

    def decrypt(self, CiphertextBlob, EncryptionContext):
        aad = json.dumps(EncryptionContext, sort_keys=True).encode()
        return {"Plaintext": AESGCM(self.master).decrypt(CiphertextBlob[:12], CiphertextBlob[12:], aad)}


def kms_client(local):
    if local:
        return LocalKms()
    import boto3

    return boto3.client("kms", region_name=os.environ.get("AWS_REGION", "ap-south-1"))


def encrypt(kms, key_id, data):
    dk = kms.generate_data_key(KeyId=key_id, KeySpec="AES_256", EncryptionContext=CONTEXT)
    nonce = os.urandom(12)
    ct = AESGCM(dk["Plaintext"]).encrypt(nonce, data, None)
    del dk["Plaintext"]  # the plaintext data key is thrown away; only the encrypted copy is kept
    b64 = lambda b: base64.b64encode(b).decode()
    return {"kms_key": dk["KeyId"], "encrypted_data_key": b64(dk["CiphertextBlob"]),
            "context": CONTEXT, "nonce": b64(nonce), "ciphertext": b64(ct)}


def decrypt(kms, env):
    edk = base64.b64decode(env["encrypted_data_key"])
    key = kms.decrypt(CiphertextBlob=edk, EncryptionContext=env["context"])["Plaintext"]
    return AESGCM(key).decrypt(base64.b64decode(env["nonce"]), base64.b64decode(env["ciphertext"]), None)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("action", choices=["encrypt", "decrypt", "selftest"])
    ap.add_argument("--key-id", default="alias/shopfast-lab111")
    ap.add_argument("--in", dest="inp")
    ap.add_argument("--out")
    a = ap.parse_args()
    kms = kms_client(a.action == "selftest")

    if a.action == "selftest":
        data = b"Invoice #1042, ShopFast, Rs 2,499.00\n" * 1000  # ~37 KB: too big for kms:Encrypt (4 KB)
        env = encrypt(kms, "local-demo-key", data)
        assert decrypt(kms, env) == data
        bad = dict(env, context={"app": "shopfast", "purpose": "something-else"})
        try:
            decrypt(kms, bad)
            print("FAIL: wrong encryption context decrypted")
            sys.exit(1)
        except Exception:
            pass
        print(f"selftest ok: {len(data)} bytes encrypted with a data key; "
              f"encrypted data key is {len(base64.b64decode(env['encrypted_data_key']))} bytes; "
              "wrong context rejected")
        return

    if a.action == "encrypt":
        env = encrypt(kms, a.key_id, open(a.inp, "rb").read())
        out = a.out or a.inp + ".enc.json"
        json.dump(env, open(out, "w"), indent=1)
        print(f"wrote {out} (data key encrypted under {env['kms_key']})")
    else:
        data = decrypt(kms, json.load(open(a.inp)))
        out = a.out or a.inp.replace(".enc.json", ".decrypted")
        open(out, "wb").write(data)
        print(f"wrote {out} ({len(data)} bytes)")


if __name__ == "__main__":
    main()
