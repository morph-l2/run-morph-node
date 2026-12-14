#!/usr/bin/env python3
from __future__ import annotations
"""
ops/snapshot/snapshot_make.py

Runs on the node server via cron (1st and 15th of each month).

Responsibilities:
  1. Stop morph-reth and morph-node
  2. Create and compress a snapshot of chain data
  3. Upload the snapshot to S3
  4. Restart morph-reth, wait for RPC, collect base_height
  5. Restart morph-node
  6. Call publish_metadata.py to write {env}/{name}.json and rebuild {env}/index.json in S3
     (the old README/.env PR flow, update_metadata.py, only runs with ENABLE_PR=1)

Setup:
  1. Clone the repo to /data/run-morph-node on the node server
  2. Copy ops/snapshot/snapshot.env.example for each environment and fill in values:
       cp ops/snapshot/snapshot.env.example ops/snapshot/snapshot-mainnet.env
       cp ops/snapshot/snapshot.env.example ops/snapshot/snapshot-hoodi.env

  3. Copy ecosystem.config.js.example, set ENV_FILE and script path, then:
       pm2 start /data/morph-hoodi/ecosystem.config.js
       pm2 save
"""

import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.resolve()))

SCRIPT_DIR = Path(__file__).parent.resolve()

# ── Env file loader ────────────────────────────────────────────────────────────

def load_env_file(path: str) -> None:
    """Parse KEY=value lines (with or without 'export' prefix) into os.environ."""
    try:
        with open(path) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("export "):
                    line = line[len("export "):]
                if "=" in line:
                    key, _, value = line.partition("=")
                    value = value.strip().strip('"').strip("'")
                    os.environ.setdefault(key.strip(), value)
    except FileNotFoundError:
        print(f"WARNING: {path} not found, relying on existing environment variables")

# ── Shell helpers ──────────────────────────────────────────────────────────────

def run(args: list, check: bool = True) -> None:
    print(f"  $ {' '.join(str(a) for a in args)}")
    subprocess.run(args, check=check)

# ── reth RPC ───────────────────────────────────────────────────────────────────

def get_block_height(rpc_url: str = "http://localhost:8545",
                     retries: int = 30, interval: int = 5) -> int:
    payload = json.dumps({
        "jsonrpc": "2.0", "method": "eth_blockNumber", "params": [], "id": 1
    }).encode()
    for i in range(1, retries + 1):
        try:
            req = urllib.request.Request(
                rpc_url, data=payload,
                headers={"Content-Type": "application/json"},
            )
            with urllib.request.urlopen(req, timeout=5) as resp:
                result = json.loads(resp.read())["result"]
                if result:
                    return int(result, 16)
        except Exception:
            pass
        print(f"  attempt {i}: reth not ready yet, retrying in {interval}s...")
        time.sleep(interval)
    raise RuntimeError("reth RPC did not become available in time")

# ── Main ───────────────────────────────────────────────────────────────────────

def main() -> None:
    env_file = os.environ.get("ENV_FILE", str(SCRIPT_DIR / "snapshot.env"))
    load_env_file(env_file)

    # SNAPSHOT_DAYS: comma-separated days of month to run (default: 13,28).
    # On other days the script exits immediately — prevents accidental runs on pm2 start.
    # Set SNAPSHOT_DAYS=any to bypass this check (e.g. for manual testing).
    snapshot_days_env = os.environ.get("SNAPSHOT_DAYS", "1,17")
    if snapshot_days_env.strip().lower() != "any":
        allowed_days = {int(d.strip()) for d in snapshot_days_env.split(",")}
        today = datetime.now().day
        if today not in allowed_days:
            print(f"Today is day {today}, not in SNAPSHOT_DAYS={snapshot_days_env}. Exiting.")
            sys.exit(0)

    environment = os.environ.get("ENVIRONMENT", "mainnet")
    morph_home  = os.environ.get("MORPH_HOME", "")
    s3_bucket   = os.environ.get("S3_BUCKET", "")

    missing = [k for k, v in [("MORPH_HOME", morph_home), ("S3_BUCKET", s3_bucket)] if not v]
    if missing:
        for k in missing:
            print(f"ERROR: {k} is required", file=sys.stderr)
        sys.exit(1)

    # reth_DB_DIR / NODE_DB_DIR point directly to the directories that will be
    # packed into the snapshot (as reth/ and data/ respectively).
    # Use `or` so that empty-string values in the env file also fall back to defaults.
    reth_db_dir   = os.environ.get("RETH_DB_DIR") or os.path.join(morph_home, "reth-data")
    node_db_dir   = os.environ.get("NODE_DB_DIR") or os.path.join(morph_home, "node-data", "data")

    # SNAPSHOT_WORK_DIR holds only the compressed archive (snapshot.tar.gz),
    # deleted after S3 upload. The snapshot is tarred directly from the live
    # data dirs — no staging copy — so this dir needs room for the archive
    # (~1/2 of the source data after gzip), not a full second copy.
    work_base     = os.environ.get("SNAPSHOT_WORK_DIR") or "/data/snapshot_work"
    snapshot_file = os.path.join(work_base, "snapshot.tar.gz")

    # Safety check: SNAPSHOT_WORK_DIR must not overlap with actual data directories.
    # The script deletes and recreates work_base at startup — if work_base IS or CONTAINS
    # a data directory, that data will be wiped. Placing work_base *inside* MORPH_HOME
    # (as a dedicated subdirectory) is safe as long as it doesn't overlap with reth/node data.
    def _is_subpath(child: str, parent: str) -> bool:
        child  = os.path.realpath(child)
        parent = os.path.realpath(parent)
        return child == parent or child.startswith(parent.rstrip("/") + "/")

    # Only block overlap with the actual data dirs, not with MORPH_HOME itself.
    protected = {"RETH_DB_DIR": reth_db_dir, "NODE_DB_DIR": node_db_dir}
    for var, path in protected.items():
        if not path:
            continue
        if _is_subpath(path, work_base) or _is_subpath(work_base, path):
            print(
                f"ERROR: SNAPSHOT_WORK_DIR={work_base!r} overlaps with {var}={path!r}.\n"
                f"  SNAPSHOT_WORK_DIR must be a dedicated directory outside all data paths.",
                file=sys.stderr,
            )
            sys.exit(1)

    # SNAPSHOT_PREFIX allows different snapshot types to coexist:
    # e.g. "snapshot", "mpt-snapshot", "full-snapshot"
    snapshot_prefix   = os.environ.get("SNAPSHOT_PREFIX", "snapshot")
    date              = datetime.now().strftime("%Y%m%d")
    snapshot_name     = f"{snapshot_prefix}-{date}-1"

    os.environ["SNAPSHOT_NAME"] = snapshot_name
    os.environ["ENVIRONMENT"]   = environment

    print(f"=== Morph Snapshot: {snapshot_name} ({environment}) ===")
    print(f"Started at: {datetime.now().strftime('%Y-%m-%d %H:%M:%S UTC')}")

    # Legacy flow: open a README/.env PR through the GitHub API. Off by default;
    # metadata is published to S3 instead (see publish_metadata.py).
    enable_pr = os.environ.get("ENABLE_PR", "0") == "1"
    gh_token  = os.environ.get("GH_TOKEN", "")
    gh_repo   = os.environ.get("GITHUB_REPOSITORY", "")

    services_stopped = False
    try:
        # ── Step 0: Refuse a duplicate before any destructive operation ───────
        # One snapshot per date: stop now if its metadata is already in S3.
        from publish_metadata import ensure_not_published
        ensure_not_published(s3_bucket, environment, snapshot_name)
        # Legacy PR flow (ENABLE_PR=1) also needs its GitHub branch name to be free.
        if enable_pr and gh_token and gh_repo:
            from update_metadata import resolve_snapshot_name
            snapshot_name = resolve_snapshot_name(gh_repo, environment, snapshot_name, gh_token)
            os.environ["SNAPSHOT_NAME"] = snapshot_name
            print(f"Resolved snapshot name: {snapshot_name}")

        # ── Step 1: Stop services ─────────────────────────────────────────────
        print("\n[1/6] Stopping services...")
        run(["pm2", "stop", "morph-node"])
        run(["pm2", "stop", "morph-reth"])
        services_stopped = True
        time.sleep(10)
        print("✅ Services stopped")

        # ── Step 2: Create snapshot ───────────────────────────────────────────
        # NOTE: We tar directly from the live data directories instead of first
        # copying them into a staging area. On a single-disk host, an intermediate
        # copy would need a full second copy of the source data plus the archive
        # itself, blowing past the disk. A SINGLE tar -czf straight to .tar.gz
        # keeps peak disk usage at (source data + final archive) only. Both reth
        # and morph-node are stopped here, so the data dirs are read-only.
        #
        # tar walks multiple sources by interleaving -C (change dir) with the
        # member name that follows it. --transform is a global sed expression
        # applied to every member path; a single expression with two rules
        # rewrites both source groups into the layout the download tooling
        # expects (identical to the previous copytree output):
        #   <reth dir>              -> <snapshot_name>/reth-data/<dir>...
        #   <db> / state file (node) -> <snapshot_name>/data/<name>...
        # | is the sed delimiter (never appears in these paths).
        print("\n[2/6] Creating snapshot...")
        os.makedirs(work_base, exist_ok=True)
        if os.path.exists(snapshot_file):
            os.remove(snapshot_file)

        # reth: pack db, static_files, rocksdb, morph directories
        reth_members = ["db", "static_files", "rocksdb", "morph"]
        # node: the 5 essential db directories plus priv_validator_state.json.
        # The state file lives alongside the dbs under node_db_dir and MUST be
        # included — a validator restored without it can double-sign or refuse
        # to start (CometBFT refuses to overwrite a missing/blank state file).
        node_dbs = ["blockstore.db", "state.db", "tx_index.db",
                    "evidence.db", "signatures.db"]
        node_members = node_dbs + ["priv_validator_state.json"]
        # cs.wal only exists once the consensus module has written a WAL, so a node
        # may not have it. Pack it when present, skip it otherwise. Every other member
        # stays required: tar fails if one is missing, so an incomplete snapshot is
        # never published.
        optional_members = ["cs.wal"]
        for name in optional_members:
            if os.path.exists(os.path.join(node_db_dir, name)):
                node_members.insert(1, name)
            else:
                print(f"  NOTE: {name} not found in {node_db_dir}, skipping it")

        reth_alt = "\\|".join(reth_members)
        node_alt = "\\|".join(node_members)
        transform = (
            f"--transform=s|^\\({reth_alt}\\)|{snapshot_name}/reth-data/\\1|;"
            f"s|^\\({node_alt}\\)|{snapshot_name}/data/\\1|"
        )

        print(f"  Archiving reth data ({reth_db_dir}): {', '.join(reth_members)}")
        print(f"  Archiving node data ({node_db_dir}): {', '.join(node_members)}")
        print(f"  Compressing to {snapshot_file}  (may take a while...)")

        tar_cmd = ["tar", "-czf", snapshot_file, transform,
                   "-C", reth_db_dir, *reth_members,
                   "-C", node_db_dir, *node_members]
        run(tar_cmd)
        size = subprocess.check_output(["du", "-sh", snapshot_file]).decode().split()[0]
        print(f"✅ Snapshot created: {size}")
        
        # ── Step 3: Upload to S3 ──────────────────────────────────────────────
        print("\n[3/6] Uploading to S3...")

        # Compute SHA256 of the archive for integrity verification.
        print(f"  Computing SHA256 of {snapshot_file}  (may take a while...)")
        sha256 = hashlib.sha256()
        with open(snapshot_file, "rb") as f:
            for chunk in iter(lambda: f.read(8 * 1024 * 1024), b""):
                sha256.update(chunk)
        sha256_hex = sha256.hexdigest()
        sha256_file = snapshot_file + ".sha256"
        archive_basename = os.path.basename(snapshot_file)
        with open(sha256_file, "w") as f:
            f.write(f"{sha256_hex}  {archive_basename}\n")
        print(f"  SHA256: {sha256_hex}")

        s3_key        = f"{environment}/{snapshot_name}.tar.gz"
        s3_sha256_key = f"{environment}/{snapshot_name}.tar.gz.sha256"
        run(["aws", "s3", "cp", snapshot_file,  f"s3://{s3_bucket}/{s3_key}"])
        run(["aws", "s3", "cp", sha256_file, f"s3://{s3_bucket}/{s3_sha256_key}"])
        print(f"✅ Uploaded: s3://{s3_bucket}/{s3_key}")
        print(f"✅ Uploaded: s3://{s3_bucket}/{s3_sha256_key}")
        os.remove(snapshot_file)
        os.remove(sha256_file)
        print(f"✅ Removed local snapshot and sha256 files")

        # ── Step 4: Start reth, collect base_height ───────────────────────────
        print("\n[4/6] Starting morph-reth and collecting base_height...")
        run(["pm2", "start", "morph-reth"])
        reth_rpc = os.environ.get("RETH_RPC") or "http://127.0.0.1:8545"
        print("Waiting for reth RPC to be ready...")
        base_height = get_block_height(reth_rpc)
        os.environ["BASE_HEIGHT"] = str(base_height)
        print(f"✅ Reth base height: {base_height}")

        # ── Step 5: Start morph-node ──────────────────────────────────────────
        print("\n[5/6] Starting morph-node...")
        run(["pm2", "start", "morph-node"])
        print("✅ morph-node started")

        # ── Step 6: Publish metadata to S3 ────────────────────────────────────
        print("\n[6/6] Publishing snapshot metadata to S3...")
        print("\n" + "─" * 60)
        print("  Snapshot summary (re-run only this step with publish_metadata.py if it fails):")
        print(f"  ENVIRONMENT     = {environment}")
        print(f"  SNAPSHOT_NAME   = {snapshot_name}")
        print(f"  BASE_HEIGHT     = {base_height}")
        print(f"  S3_KEY          = s3://{s3_bucket}/{s3_key}")
        print(f"  SHA256          = {sha256_hex}")
        print("─" * 60 + "\n")
        run([sys.executable, str(SCRIPT_DIR / "publish_metadata.py")])
        if enable_pr:
            print("\nENABLE_PR=1: also opening the README/.env PR...")
            run([sys.executable, str(SCRIPT_DIR / "update_metadata.py")])

        if os.path.exists(work_base):
            shutil.rmtree(work_base)

        from update_readme import write_metric  # noqa: E402
        write_metric(1, environment, snapshot_name)

    except (Exception, KeyboardInterrupt) as e:
        if isinstance(e, KeyboardInterrupt):
            print("\nInterrupted (SIGINT received).", file=sys.stderr)
        else:
            print(f"\nERROR: {e}", file=sys.stderr)
        if services_stopped:
            print("Recovering services...")
            run(["pm2", "start", "morph-reth"], check=False)
            run(["pm2", "start", "morph-node"], check=False)
            print("Services recovered.")
        try:
            from update_readme import write_metric  # noqa: E402
            write_metric(0, environment, snapshot_name)
        except Exception:
            pass
        sys.exit(1)

    print(f"\n=== Done at {datetime.now().strftime('%Y-%m-%d %H:%M:%S UTC')} ===")


if __name__ == "__main__":
    main()

