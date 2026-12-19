#!/usr/bin/env python3
"""Offline linter for KMS key policies. Run it in CI before `terraform apply`.

Checks:
  CRITICAL  Principal "*" (or AWS "*") with Allow and no condition
  HIGH      a non-root principal gets kms:* or kms:Decrypt together with kms:ScheduleKeyDeletion
            (no separation of duties)
  HIGH      no statement for the account root (risk of locking yourself out)
  MEDIUM    key users can Decrypt without kms:ViaService or encryption-context conditions
  MEDIUM    IAM users (not roles) in the policy

Usage:
  python3 key_policy_lint.py policy.json
  aws kms get-key-policy --key-id alias/shopfast-data --query Policy --output text | python3 key_policy_lint.py -
Exit code 2 if any CRITICAL/HIGH finding.
"""
import json
import re
import sys

CRYPTO = {"kms:decrypt", "kms:encrypt", "kms:reencrypt*", "kms:reencryptfrom", "kms:generatedatakey*", "kms:generatedatakey"}


def as_list(x):
    return x if isinstance(x, list) else [x]


def principals(stmt):
    p = stmt.get("Principal", {})
    if p == "*":
        return ["*"]
    out = []
    for v in p.values():
        out += as_list(v)
    return out


def lint(policy):
    findings = []
    stmts = as_list(policy.get("Statement", []))
    has_root = False
    for i, s in enumerate(stmts):
        if s.get("Effect") != "Allow":
            continue
        sid = s.get("Sid", f"#{i}")
        acts = {a.lower() for a in as_list(s.get("Action", []))}
        ps = principals(s)
        cond = s.get("Condition", {})
        roots = [p for p in ps if re.fullmatch(r"arn:aws[\w-]*:iam::\d{12}:root|\d{12}", p)]
        if roots:
            has_root = True
        if "*" in ps and not cond:
            findings.append(("CRITICAL", sid, "anyone (Principal *) is allowed with no condition"))
        non_root = [p for p in ps if p not in roots]
        if not non_root:
            continue
        can_crypto = "kms:*" in acts or any(a in CRYPTO or a.startswith("kms:generatedatakey") for a in acts)
        can_delete = "kms:*" in acts or "kms:schedulekeydeletion" in acts
        if "kms:*" in acts:
            findings.append(("HIGH", sid, f"kms:* for {non_root}: they can decrypt AND delete the key"))
        elif can_crypto and can_delete:
            findings.append(("HIGH", sid, f"{non_root} can both decrypt and schedule deletion"))
        if can_crypto and "kms:*" not in acts:
            flat = json.dumps(cond).lower()
            if "kms:viaservice" not in flat and "kms:encryptioncontext" not in flat:
                findings.append(("MEDIUM", sid, "crypto allowed without kms:ViaService / encryption context condition"))
        if any(":user/" in p for p in non_root):
            findings.append(("MEDIUM", sid, "IAM user in key policy: prefer roles"))
    if not has_root:
        findings.append(("HIGH", "-", "no account-root statement: a mistake can lock everyone out of this key"))
    return findings


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)
    src = sys.stdin if sys.argv[1] == "-" else open(sys.argv[1])
    findings = lint(json.load(src))
    if not findings:
        print("OK: no findings")
    for sev, sid, msg in findings:
        print(f"{sev:9} {sid:28} {msg}")
    sys.exit(2 if any(f[0] in ("CRITICAL", "HIGH") for f in findings) else 0)


if __name__ == "__main__":
    main()
