#!/usr/bin/env python3
"""Find hard-coded secrets in a folder before they reach Git (offline, no AWS needed).

Usage:
  python3 secret_scan.py sample-app/
  python3 secret_scan.py .            # your own repo
Exit code 2 if anything is found (use it as a pre-commit hook or CI step).
This is a teaching tool. In real pipelines use GitHub secret scanning / push protection,
git-secrets, gitleaks or trufflehog as well.
"""
import os
import re
import sys

# (name, regex, group that holds the value to show masked)
RULES = [
    ("AWS access key ID", re.compile(r"\b(AKIA|ASIA)[0-9A-Z]{16}\b"), 0),
    ("AWS secret access key", re.compile(r"(?i)aws_?secret_?access_?key\s*[:=]\s*['\"]?([A-Za-z0-9/+=]{40})"), 1),
    ("Private key", re.compile(r"-----BEGIN (RSA |EC |OPENSSH |)PRIVATE KEY-----"), 0),
    ("Password in URL", re.compile(r"\b[a-z][a-z0-9+.-]*://[^:\s/@]+:([^@\s]{4,})@"), 1),
    ("Razorpay live key", re.compile(r"\brzp_live_[A-Za-z0-9]{10,}"), 0),
    # quoted value in code: JWT_SECRET = "abc..."  /  password: 'abc...'
    ("Password assignment", re.compile(r"(?i)\b\w*(passw(or)?d|pwd|secret|api_?key|token)\w*\s*[:=]\s*(['\"])([^'\"\s]{6,})\3"), 4),
    # .env style: DB_PASSWORD=abc...
    ("Password in .env", re.compile(r"(?i)^\s*\w*(passw(or)?d|pwd|secret|api_?key|token)\w*\s*=\s*([^'\"\s#]{6,})\s*$"), 3),
]
SKIP_DIRS = {".git", ".terraform", "node_modules", "__pycache__", ".venv"}
SAFE_VALUES = re.compile(r"(?i)^(\$\{?|<|os\.environ|getenv|secretsmanager|arn:aws|changeme$|example|xxx)")


def mask(s):
    return s[:4] + "…" + s[-2:] if len(s) > 8 else "****"


def scan(root):
    hits = []
    for d, dirs, files in os.walk(root):
        dirs[:] = [x for x in dirs if x not in SKIP_DIRS]
        for f in files:
            p = os.path.join(d, f)
            try:
                lines = open(p, encoding="utf-8", errors="ignore").read().splitlines()
            except OSError:
                continue
            for n, line in enumerate(lines, 1):
                for name, rx, grp in RULES:
                    m = rx.search(line)
                    if not m:
                        continue
                    value = m.group(grp)
                    if name.startswith("Password") and SAFE_VALUES.match(value):
                        continue  # reads from env / Secrets Manager / placeholder: fine
                    hits.append((p, n, name, mask(value)))
                    break  # one finding per line is enough
    return hits


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    hits = scan(root)
    for p, n, name, v in hits:
        print(f"{p}:{n}: {name}: {v}")
    print(f"\n{len(hits)} possible secret(s) found." + (" Move them to Secrets Manager and rotate them!" if hits else ""))
    sys.exit(2 if hits else 0)


if __name__ == "__main__":
    main()
