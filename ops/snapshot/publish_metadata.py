#!/usr/bin/env python3
"""
Publish snapshot metadata to S3 once a snapshot has been uploaded.

Writes two kinds of objects under the environment's own prefix, so a server
whose IAM role covers only that prefix can do it:

  {env}/{snapshot_name}.json   metadata of this snapshot
  {env}/index.json             newest INDEX_LIMIT snapshots of the env, rebuilt
                               from the per-snapshot files already in S3

index.json is always rebuilt from what is in S3 (never appended to), so a
failed or racing run heals itself on the next one.

This replaces the old flow in update_metadata.py (branch + README/.env + PR).

Environment variables:
  ENVIRONMENT          mainnet | hoodi
  SNAPSHOT_NAME        e.g. snapshot-archive-20261117-1
  BASE_HEIGHT          L2 base height of the snapshot
  S3_BUCKET            bucket that holds the snapshot archive
  L1_MSG_HEIGHT        (optional) skip the indexer, use this value
  DERIV_HEIGHT         (optional) skip the indexer, use this value
  EXPLORER_INDEXER_URL (optional) indexer base URL override
  INDEX_LIMIT          (optional) entries in index.json (default 9)
  DRY_RUN              set to 1 to print what would be written, write nothing

It can be run on its own to retry just this step after the upload succeeded:
  ENVIRONMENT=hoodi SNAPSHOT_NAME=snapshot-20261115-1 BASE_HEIGHT=11729740 \\
    S3_BUCKET=... python3 publish_metadata.py
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.resolve()))

CDN_BASE = "https://snapshot.morph.network"
ENVIRONMENTS = ("mainnet", "hoodi")
CACHE = "max-age=300"

# Strict allow-list: the name ends up in S3 keys, URLs and a web page.
NAME_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*-(\d{8})-\d+$")
SHA_RE = re.compile(r"^[0-9a-f]{64}$")


# ── S3 helpers ────────────────────────────────────────────────────────────────

def aws(*args: str, data: bytes | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(["aws", *args], input=data, capture_output=True)


def _err(p: subprocess.CompletedProcess) -> str:
    return p.stderr.decode(errors="replace").strip()


def object_exists(bucket: str, key: str) -> bool:
    """True/False, and raise when S3 gives an answer that is neither (e.g. 403)."""
    p = aws("s3api", "head-object", "--bucket", bucket, "--key", key)
    if p.returncode == 0:
        return True
    msg = _err(p)
    if "404" in msg or "Not Found" in msg:
        return False
    raise RuntimeError(f"cannot tell whether s3://{bucket}/{key} exists: {msg[:200]}")


def ensure_not_published(bucket: str, environment: str, snapshot_name: str) -> None:
    """Refuse to start a snapshot whose metadata was already published (one per date)."""
    key = f"{environment}/{snapshot_name}.json"
    if object_exists(bucket, key):
        raise RuntimeError(
            f"s3://{bucket}/{key} already exists: {snapshot_name} was already created.\n"
            f"  Use a different SNAPSHOT_PREFIX, or remove that object first to re-run."
        )


def put_json(bucket: str, key: str, obj: dict) -> None:
    body = (json.dumps(obj, indent=2) + "\n").encode()
    p = aws("s3", "cp", "-", f"s3://{bucket}/{key}",
            "--content-type", "application/json", "--cache-control", CACHE, data=body)
    if p.returncode != 0:
        raise RuntimeError(f"upload s3://{bucket}/{key} failed: {_err(p)}")
    print(f"  uploaded s3://{bucket}/{key}")


def get_json(bucket: str, key: str) -> dict | None:
    p = aws("s3", "cp", f"s3://{bucket}/{key}", "-")
    if p.returncode != 0:
        print(f"  WARN cannot read s3://{bucket}/{key}: {_err(p)[:120]}", file=sys.stderr)
        return None
    try:
        return json.loads(p.stdout)
    except ValueError:
        print(f"  WARN s3://{bucket}/{key} is not valid JSON, skipped", file=sys.stderr)
        return None


# ── Metadata ──────────────────────────────────────────────────────────────────

def archive_info(bucket: str, environment: str, name: str) -> dict:
    """Size, upload time and sha256 of the snapshot archive already in S3."""
    key = f"{environment}/{name}.tar.gz"
    p = aws("s3api", "head-object", "--bucket", bucket, "--key", key, "--output", "json")
    if p.returncode != 0:
        raise RuntimeError(f"archive s3://{bucket}/{key} not found: {_err(p)[:200]}")
    info = json.loads(p.stdout)
    sha = None
    s = aws("s3", "cp", f"s3://{bucket}/{key}.sha256", "-")
    if s.returncode == 0 and s.stdout.split():
        token = s.stdout.split()[0].decode(errors="replace")
        if SHA_RE.match(token):
            sha = token
    return {"size": info.get("ContentLength"), "last_modified": info.get("LastModified"), "sha256": sha}


def build_entry(environment: str, name: str, deriv: str, l1: str, base: str, extra: dict) -> dict:
    m = NAME_RE.match(name)
    if not m:
        raise RuntimeError(f"invalid snapshot name {name!r}")
    for label, value in (("derivation_start_height", deriv), ("l1_msg_start_height", l1), ("l2_base_height", base)):
        if not re.fullmatch(r"\d{1,20}", str(value)):
            raise RuntimeError(f"{label} must be a number, got {value!r}")
    d = m.group(1)
    return {
        "name": name,
        "environment": environment,
        "date": f"{d[:4]}-{d[4:6]}-{d[6:]}",
        "client": "reth" if "reth" in name else "geth",
        "archive": "archive" in name,
        "derivation_start_height": int(deriv),
        "l1_msg_start_height": int(l1),
        "l2_base_height": int(base),
        "url": f"{CDN_BASE}/{environment}/{name}.tar.gz",
        "size": extra.get("size"),
        "last_modified": extra.get("last_modified"),
        "sha256": extra.get("sha256"),
    }


def valid_entry(environment: str, name: str, e: dict | None) -> bool:
    return bool(
        e and e.get("name") == name and e.get("environment") == environment
        and all(isinstance(e.get(k), int) for k in
                ("derivation_start_height", "l1_msg_start_height", "l2_base_height"))
    )


def rebuild_index(bucket: str, environment: str, limit: int, dry_run: bool) -> dict:
    """Build index.json from the per-snapshot files in S3: newest `limit` by date in the name."""
    p = aws("s3api", "list-objects-v2", "--bucket", bucket, "--prefix", f"{environment}/",
            "--query", "Contents[].Key", "--output", "json")
    if p.returncode != 0:
        raise RuntimeError(f"listing s3://{bucket}/{environment}/ failed: {_err(p)[:200]}")
    keys = json.loads(p.stdout or "null") or []
    pattern = re.compile(rf"^{re.escape(environment)}/([a-z0-9-]+)\.json$")
    names = []
    for k in keys:
        m = pattern.match(k)
        if m and m.group(1) != "index" and NAME_RE.match(m.group(1)):
            names.append(m.group(1))
    names.sort(key=lambda n: (-int(NAME_RE.match(n).group(1)), n))

    entries = []
    for name in names:
        if len(entries) >= limit:
            break
        e = get_json(bucket, f"{environment}/{name}.json")
        if valid_entry(environment, name, e):
            entries.append(e)
        else:
            print(f"  WARN {name}.json has an unexpected shape, skipped", file=sys.stderr)
    from datetime import datetime, timezone
    return {"environment": environment,
            "updated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "snapshots": entries}


# ── Main ──────────────────────────────────────────────────────────────────────

def main() -> None:
    dry_run = os.environ.get("DRY_RUN", "0") == "1"
    required = ["ENVIRONMENT", "SNAPSHOT_NAME", "BASE_HEIGHT", "S3_BUCKET"]
    missing = [v for v in required if not os.environ.get(v)]
    if missing:
        sys.exit(f"ERROR: missing required env vars: {', '.join(missing)}")

    environment = os.environ["ENVIRONMENT"]
    name = os.environ["SNAPSHOT_NAME"]
    base = os.environ["BASE_HEIGHT"]
    bucket = os.environ["S3_BUCKET"]
    limit = int(os.environ.get("INDEX_LIMIT", "9"))
    if environment not in ENVIRONMENTS:
        sys.exit(f"ERROR: unknown ENVIRONMENT {environment!r}, expected one of {', '.join(ENVIRONMENTS)}")

    try:
        l1 = os.environ.get("L1_MSG_HEIGHT", "")
        deriv = os.environ.get("DERIV_HEIGHT", "")
        if l1 and deriv:
            print("\n[1/3] Using provided heights (indexer skipped)")
        else:
            from update_metadata import fetch_metadata
            print(f"\n[1/3] Fetching heights from indexer (base_height={base}) ...")
            l1, deriv = fetch_metadata(environment, base)
        print(f"      l1_msg_start_height     = {l1}")
        print(f"      derivation_start_height = {deriv}")

        entry = build_entry(environment, name, deriv, l1, base, archive_info(bucket, environment, name))

        print(f"\n[2/3] Writing {environment}/{name}.json")
        if dry_run:
            print("[DRY RUN] would upload:\n" + json.dumps(entry, indent=2))
        else:
            put_json(bucket, f"{environment}/{name}.json", entry)

        print(f"\n[3/3] Rebuilding {environment}/index.json (newest {limit})")
        index = rebuild_index(bucket, environment, limit, dry_run)
        if dry_run:
            print(f"[DRY RUN] index would hold {len(index['snapshots'])} entries: "
                  + ", ".join(e["name"] for e in index["snapshots"]))
        else:
            put_json(bucket, f"{environment}/index.json", index)
        print(f"\n✅ Metadata published for {name}")
    except Exception as exc:
        print(f"\nERROR: {exc}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
