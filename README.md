# run-morph-node

`run-morph-node` is a repository designed to facilitate the deployment and management of Morph nodes using Docker or standalone binaries. Morph is an innovative platform that enhances Ethereum Layer 2 scalability by combining optimistic rollups and zk technology, aiming to revolutionize consumer blockchain applications.

## Features

- **Dockerized & Binary Deployment**: Run Morph nodes via Docker Compose or standalone host binaries.
- **Network Support**: Provides configurations for both Mainnet and Hoodi testnet environments.
- **Execution Client Choice**: Run the execution layer with **reth** (`morph-reth`, progressively replacing `go-ethereum`) or **geth** (`go-ethereum`).
- **Snapshot Synchronization**: Supports resumable snapshot downloads with automatic SHA-256 verification.

## Prerequisites

- **Docker mode**:
  - **Docker** and **Docker Compose v2** (`docker compose`; legacy `docker-compose` is used as a fallback).
  - `wget`, `tar`, `openssl` (and optionally `pigz` for faster multi-core snapshot extraction).
- **Binary mode**:
  - **morph-reth**: either download a pre-built Linux (`x86_64` / `aarch64`) binary with `make download-reth-binary`, or build from source with **Rust >= 1.95**, **Cargo**, `libclang-dev`, and `pkg-config`.
  - **morphnode / geth**: **Go >= 1.24** to build from the pinned git submodules.
- **CPU baseline for pre-built `morph-reth` artifacts**:
  - Published `ghcr.io/morph-l2/morph-reth` Docker images and Linux `x86_64` GitHub Release binaries are compiled with `x86-64-v3 + pclmulqdq` (Intel Haswell+ / AMD Excavator+). Older x86_64 CPUs (or VMs exposing `qemu64` / `x86-64-v1`) will crash with `SIGILL` and should build from source with `make build-reth`.

## Quick Start

1. **Clone the Repository**:

   ```bash
   git clone https://github.com/morph-l2/run-morph-node.git
   ```

2. **Navigate to the Node Directory**:

   ```bash
   cd run-morph-node/morph-node
   ```

3. **Configure Environment Variables**:

   Edit `.env` (Mainnet) or `.env_hoodi` (Hoodi) if needed. For example, set `MORPH_HOME` (or `RETH_HOME` independently) to store data on an external disk, and replace the public `L1_ETH_RPC` / `L1_BEACON_CHAIN_RPC` defaults with dedicated endpoints for production or validator workloads.

4. **One-Command Quickstart (Recommended)**:

   Downloads the matching snapshot (with automatic `.sha256` verification), places the data, generates `jwt-secret.txt`, and starts the node:

   ```bash
   # morph-reth (Docker)
   make quickstart-mainnet-reth-node
   make quickstart-hoodi-reth-node

   # go-ethereum (Docker)
   make quickstart-mainnet-node
   make quickstart-hoodi-node
   ```

5. **Manual Snapshot Download and Placement (Optional)**:

   - Download and extract the latest **reth** snapshot (verifies `.sha256` automatically; set `SKIP_SHA256_CHECK=1` to bypass):

     ```bash
     make download-and-decompress-mainnet-reth-snapshot
     make download-and-decompress-hoodi-reth-snapshot
     ```

   - Or download the latest **geth** snapshot:

     ```bash
     make download-and-decompress-mainnet-snapshot
     make download-and-decompress-hoodi-snapshot
     ```

   - **Reth snapshot layout** (`*-reth-*` rows in the snapshot table): its tarball contains a `reth-data/` tree plus `data/` for `morph-node`. `static-nodes.json` is already tracked in `mainnet/reth-data/` and `hoodi/reth-data/` and parsed into `--trusted-peers`. When placing manually (first `set -a; source .env; set +a` or `.env_hoodi`), clear any previous `node-data/data/` and `node-data/node-data/` contents first so `mv` does not collide with stale directories and `morphnode` starts from the snapshot's L1 heights:

     ```bash
     rm -rf ${RETH_HOME}/reth-data/db ${RETH_HOME}/reth-data/static_files \
            ${RETH_HOME}/reth-data/rocksdb ${RETH_HOME}/reth-data/morph \
            ${RETH_HOME}/reth-data/historical-proofs ${RETH_HOME}/reth-data/reth.toml
     rm -rf ${RETH_HOME}/node-data/data/* ${RETH_HOME}/node-data/node-data
     mv ${RETH_HOME}/snapshot-archive-reth-20261117-1/reth-data/* ${RETH_HOME}/reth-data/
     mv ${RETH_HOME}/snapshot-archive-reth-20261117-1/data/* ${RETH_HOME}/node-data/data/
     ```

     Directory layout:

     ```text
     └── ${RETH_HOME}
         ├── reth-data // data directory for morph-reth
         │   ├── db // from snapshot/reth-data
         │   ├── static_files // from snapshot/reth-data
         │   ├── rocksdb // from snapshot/reth-data
         │   ├── morph // from snapshot/reth-data (reference index)
         │   ├── logs // rotating reth.log files under logs/<chain_id>/
         │   └── static-nodes.json // tracked in repo, parsed into --trusted-peers
         └── node-data // data directory for morph-node
             ├── config
             │   ├── config.toml
             │   └── genesis.json
             └── data // data directory from snapshot/data
     ```

   - **Geth snapshot layout**:

     ```bash
     rm -rf ${MORPH_HOME}/geth-data/geth ${MORPH_HOME}/node-data/data/* ${MORPH_HOME}/node-data/node-data
     mv ${MORPH_HOME}/snapshot-20261117-1/geth ${MORPH_HOME}/geth-data/
     mv ${MORPH_HOME}/snapshot-20261117-1/data/* ${MORPH_HOME}/node-data/data/
     ```

     Directory layout:

     ```text
     └── ${MORPH_HOME}
         ├── geth-data // data directory for geth
         │   └── geth // directory from snapshot/geth
         └── node-data // data directory for morph-node
             ├── config
             │   ├── config.toml
             │   └── genesis.json
             └── data // data directory from snapshot/data
     ```

6. **Run the Node**:

   ```bash
   # morph-reth (detached Docker Compose)
   make run-reth-node        # mainnet
   make run-hoodi-reth-node  # hoodi

   # go-ethereum (detached Docker Compose)
   make run-node             # mainnet
   make run-hoodi-node       # hoodi
   ```

### Running with `morph-reth`

`morph-reth` uses a **separate execution-client data directory** (`${RETH_HOME}/reth-data`) and a **different snapshot** than `geth` (the `*-reth-*` rows in the [Snapshot Information](#snapshot-information) table). The `morph-node` consensus/derivation layer is identical, but its `node-data/data` MUST come from the same paired snapshot as `reth-data`.

- **Docker Compose**:

  ```bash
  make run-reth-node              # mainnet (detached, sets RETH_UID/RETH_GID to host user)
  make run-hoodi-reth-node        # hoodi
  make stop-reth-node             # stops mainnet morph-node first, then morph-reth cleanly
  make rm-reth-node
  make stop-hoodi-reth-node       # stops hoodi stack (when RETH_CONTAINER_NAME differs in .env_hoodi)
  make rm-hoodi-reth-node
  make clean-mainnet-reth         # clean mainnet reth + node DBs (keeps config & static-nodes.json)
  make clean-hoodi-reth           # clean hoodi reth + node DBs
  ```

  > **Bind-mount permissions on Linux**: the published `ghcr.io/morph-l2/morph-reth` image sets `USER morph-reth` (non-root system UID), while `ghcr.io/morph-l2/node` and `ghcr.io/morph-l2/go-ethereum` default to `root`. All Makefile targets automatically pass host UID/GID (`RETH_UID`/`RETH_GID` for `docker-compose.reth.yml`, `MORPH_UID`/`MORPH_GID` for `docker-compose.yml`) to both the execution client and `morph-node` containers so host bind mounts stay owned by your host user (ensuring `make clean-*`, snapshot updates, and switching between Docker and binary modes work without `Permission denied`). Direct `docker compose` invocations fall back to `0:0` unless overridden.

- **Binary mode** (pre-built Linux binary or build from the pinned `morph-reth` git submodule):

  ```bash
  # Option A (Linux x86_64 / aarch64): download official verified release binary
  make download-reth-binary build-morphnode

  # Option B: build both morph-reth and morphnode from source
  make build-reth-all

  # Start / stop
  make run-reth-node-binary        # mainnet
  make run-hoodi-reth-node-binary  # hoodi
  make stop-binary                 # stops morphnode first, then waits for reth/geth DB flush

  # Or one-command quickstart (builds from source + downloads reth snapshot + runs)
  make quickstart-mainnet-reth-node-binary
  make quickstart-hoodi-reth-node-binary
  ```

  `build-reth` initializes the `morph-reth` git submodule (`../morph-reth`) and builds the pinned tag `v$(RETH_VERSION)` (default `1.5.0`, kept in sync with the image in `docker-compose.reth.yml`) using the `profiling` Cargo profile (override with `RETH_BUILD_PROFILE=release`). Both `build-reth` and `download-reth-binary` verify the installed binary's `--version` against `RETH_VERSION` and automatically refresh it on version bumps (or when `FORCE_BUILD=1`). Bump all versions together with:

  ```bash
  make set-versions GETH_VERSION=2.2.8 NODE_VERSION=0.6.5 RETH_VERSION=1.5.0
  ```

- **Launch command & customization**:

  `entrypoint-reth.sh` parses `static-nodes.json` into `--trusted-peers` (with discovery disabled) and launches:

  ```bash
  morph-reth node \
    --chain <mainnet|hoodi> \
    --datadir $RETH_DATADIR \
    --ipcdisable \
    --http --http.addr 0.0.0.0 --http.port 8545 --http.corsdomain '*' \
    --http.api "$RETH_HTTP_API" \
    --ws --ws.addr 0.0.0.0 --ws.port 8546 --ws.origins '*' \
    --ws.api "$RETH_WS_API" \
    --authrpc.addr 0.0.0.0 --authrpc.port 8551 --authrpc.jwtsecret /jwt-secret.txt \
    --disable-discovery --nat none \
    --metrics 0.0.0.0:6060 \
    --log.file.directory "$LOG_DIR" --log.file.filter "$RETH_LOG_FILTER" \
    --trusted-peers "$TRUSTED_PEERS" \
    $RETH_EXTRA_FLAGS
  ```

  Configurable environment variables in `.env` / `.env_hoodi`:
  - `RETH_HTTP_API` / `RETH_WS_API`: default `web3,debug,eth,txpool,net,trace`. Note: in `morph-reth v1.5.0` the `morph_` RPC namespace (`morph_getTransactionHashesByReference`) is registered unconditionally and `"morph"` is rejected by `--http.api`/`--ws.api`. When upgrading to a release containing `morph-reth` PR #241 (`>v1.5.0`), append `,morph` to `RETH_HTTP_API` / `RETH_WS_API` to keep `morph_` methods enabled.
  - `RETH_EXTRA_FLAGS`: extra CLI flags appended verbatim to `morph-reth node` (e.g. `--full`, `--txpool.*`, `--engine.persistence-threshold`).
  - `RETH_LOG_FILTER`: rotating log file filter (default `info`, written under `reth-data/logs/<chain_id>/reth.log`).
  - `RETH_METRICS_PORT` / `RETH_P2P_PORT` / `RETH_RPC_PORT` / `RETH_WS_PORT`: host port bindings for Docker Compose (Prometheus metrics on `6060` work with the unified Grafana dashboard shipped in `morph-reth/etc/`).

- **Storage & pruning constraint**:

  `morph-reth` runs in archive mode by default, matching `snapshot-archive-reth-*`. Do **not** pass `--minimal` or `--prune.bodies.*` in `RETH_EXTRA_FLAGS`: Morph's mandatory reference index requires canonical block bodies from Jade onward, and `morph-reth` refuses to start if bodies-history pruning is configured.

- **Historical proofs (`--proofs-history`, optional for prover-facing nodes)**:

  Set `RETH_PROOFS_HISTORY=true` (and optionally `RETH_PROOFS_WINDOW`, `RETH_PROOF_PERMITS`) in `.env` / `.env_hoodi` **only on a restored post-Jade paired snapshot** (never an empty DB). `entrypoint-reth.sh` verifies `${RETH_DATADIR}/db` exists, idempotently runs `morph-reth proofs init`, and launches `morph-reth node --proofs-history`.

  On first start, `proofs init` copies the full state at the current tip into `reth-data/historical-proofs`; on mainnet this can take a long time (progress and ETA are logged as `Processed entries`). The engine RPC only opens after it finishes, so binary mode (`run-binary-reth.sh`) waits without a timeout when `RETH_PROOFS_HISTORY=true` (set `RETH_READY_TIMEOUT=<seconds>` to bound it), and in Docker the healthcheck reports `unhealthy` until then (the container is not restarted). Init is resumable: stopping during init (Ctrl+C, `make stop-binary`, `docker stop`) interrupts it cleanly and the next start continues from the last committed batch, as long as the chain tip has not moved in between. If the node was run without `RETH_PROOFS_HISTORY` after an interrupted init, delete `reth-data/historical-proofs` before enabling it again.

### Running with `go-ethereum` (`geth`)

- **Docker Compose**:

  ```bash
  make run-node            # mainnet (detached, sets MORPH_UID/MORPH_GID to host user)
  make run-hoodi-node      # hoodi
  make stop-node           # stops morph-node first, then morph-geth cleanly
  make rm-node
  make clean-mainnet-binary # clean mainnet geth + node DBs (keeps config & static-nodes.json)
  make clean-hoodi-binary   # clean hoodi geth + node DBs
  ```

- **Binary mode** (build `geth` + `morphnode` from the pinned git submodules):

  ```bash
  make build                    # builds ./bin/geth and ./bin/morphnode
  make run-node-binary          # mainnet
  make run-hoodi-node-binary    # hoodi
  make stop-binary              # stops morphnode first, then waits for geth DB flush

  # Or one-command quickstart (builds + downloads geth snapshot + runs)
  make quickstart-mainnet-node-binary
  make quickstart-hoodi-node-binary
  ```

### Migrating from `geth` to `morph-reth`

Because `morph-reth` and `geth` use different snapshot formats and their EL state must stay locked to `morph-node`'s `node-data/data` at the exact same block height, do **not** point `morph-reth` at a `geth` datadir or reuse `node-data/data` from a running `geth` node.

- **Option A — In-place cutover**:

  1. Stop and remove the `geth` stack: `make stop-node && make rm-node` (or `make stop-binary`).
  2. Clean old snapshot data (keeps `config.toml`, `genesis.json`, `static-nodes.json`): `make clean-mainnet-binary` (or `make clean-hoodi-binary`).
  3. Bootstrap and start `morph-reth` with its paired snapshot: `make quickstart-mainnet-reth-node` (or `make quickstart-hoodi-reth-node`). Note: `setup-snapshot-data-reth` also safely replaces any leftover `node-data/data/*` and `node-data/node-data` automatically.
  4. Once verified, you can reclaim disk space from `${MORPH_HOME}/geth-data/geth`.

- **Option B — Side-by-side / shadow run before cutting over traffic**:

  Use distinct `RETH_HOME`, `JWT_SECRET_FILE`, ports, container names, and `COMPOSE_PROJECT_NAME` so `morph-reth` runs alongside an existing `geth` node without collisions:

  ```bash
  # 1. One-command bootstrap + foreground shadow run (creates jwt-secret.txt,
  #    copies config/static-nodes.json, restores the reth snapshot, and starts both containers):
  make quickstart-mainnet-reth-node \
    RETH_HOME=/data/morph-mainnet-reth \
    JWT_SECRET_FILE=/data/morph-mainnet-reth/jwt-secret.txt \
    RETH_RPC_PORT=18545 RETH_WS_PORT=18546 RETH_METRICS_PORT=16060 RETH_P2P_PORT=30304 \
    RETH_CONTAINER_NAME=morph-reth-shadow RETH_NODE_CONTAINER_NAME=morph-node-shadow \
    COMPOSE_PROJECT_NAME=morph-reth-shadow

  # 2. Or, after bootstrapping RETH_HOME and jwt-secret.txt, run detached:
  RETH_UID=$(id -u) RETH_GID=$(id -g) \
  RETH_HOME=/data/morph-mainnet-reth \
  JWT_SECRET_FILE=/data/morph-mainnet-reth/jwt-secret.txt \
  RETH_RPC_PORT=18545 RETH_WS_PORT=18546 RETH_METRICS_PORT=16060 RETH_P2P_PORT=30304 \
  RETH_CONTAINER_NAME=morph-reth-shadow RETH_NODE_CONTAINER_NAME=morph-node-shadow \
  COMPOSE_PROJECT_NAME=morph-reth-shadow \
  docker compose -f docker-compose.reth.yml --env-file .env up -d node

  # 3. Stop and remove only the shadow stack (do NOT run plain `make stop-reth-node`,
  #    which targets the default `morph-node`/`morph-reth` container names):
  make stop-reth-node rm-reth-node \
    RETH_CONTAINER_NAME=morph-reth-shadow RETH_NODE_CONTAINER_NAME=morph-node-shadow
  ```

### Running as a validator (batch verification mode)

There is no separate validator service anymore — every node self-verifies L1 batches. The mode is controlled by `DERIVATION_VERIFY_MODE` (`--derivation.verify-mode`) in the env file:

- `local` (default): rebuild the blob from local L2 blocks and compare versioned hashes against L1. No beacon fetch on the happy path.
- `layer1`: pull the L1 beacon blob, decode it, and derive via the engine — equivalent to the former validator node.

`L1_BEACON_CHAIN_RPC` is required in **both** modes — the node exits at startup without it, and it must point to an L1 **Beacon REST API** (`/eth/v1/beacon/...`), not an L1 execution JSON-RPC URL.

Two ways to enable `layer1` mode:

- **Validator commands** (reth and geth):
  - **Reth (Docker)**: `make run-reth-validator` / `make run-hoodi-reth-validator` (stop/remove: `make stop-reth-validator` / `make rm-reth-validator`).
  - **Reth (Binary)**: `make run-reth-validator-binary` / `make run-hoodi-reth-validator-binary`.
  - **Geth (Docker / Binary)**: `make run-validator` / `make run-hoodi-validator` (or `-binary`; stop/remove: `make stop-validator` / `make rm-validator`).
- **Env var**: set `DERIVATION_VERIFY_MODE=layer1` in `.env` / `.env_hoodi`, then run `make run-reth-node` (or `make run-node`).

> `L1_SEQUENCER_CONTRACT` and `CONSENSUS_SWITCH_HEIGHT` are hardcoded per-network defaults in the binary and must not be set as operator config.

## Snapshot Information

The table below provides the node snapshot data and corresponding download URLs. Ensure the snapshot name and heights in `.env`/`.env_hoodi` match the selected snapshot.

> **geth vs reth snapshots:** rows whose name contains `reth` (e.g. `snapshot-archive-reth-*`) are for the **reth** execution client and must be used with the `*-reth-*` make targets; the other rows are **geth** snapshots. The two are not interchangeable. Set `MAINNET_SNAPSHOT_NAME`/`HOODI_SNAPSHOT_NAME` for geth and `MAINNET_RETH_SNAPSHOT_NAME`/`HOODI_RETH_SNAPSHOT_NAME` for reth in the env files.
>
> Because the two clients use different snapshots, the height variables are also split: the geth path uses `DERIVATION_START_HEIGHT`/`L1_MSG_START_HEIGHT`/`L2_BASE_HEIGHT`, and the reth path uses `RETH_DERIVATION_START_HEIGHT`/`RETH_L1_MSG_START_HEIGHT`/`RETH_L2_BASE_HEIGHT`. Ensure each set matches the height row of its selected snapshot.

**For mainnet**:

| Snapshot Name                                                                         | Derivation Start Height | L1 Msg Start Height | L2 Base Height |
|:--------------------------------------------------------------------------------------|:------------------------|:--------------------|:---------------|
| [snapshot-archive-20261117-1](https://snapshot.morph.network/mainnet/snapshot-archive-20261117-1.tar.gz) | 26430867 | 26425693 | 29942294 |
| [snapshot-20261117-1](https://snapshot.morph.network/mainnet/snapshot-20261117-1.tar.gz) | 26430867 | 26425693 | 29942295 |
| [snapshot-archive-reth-20261117-1](https://snapshot.morph.network/mainnet/snapshot-archive-reth-20261117-1.tar.gz) | 26430867 | 26425693 | 29942295 |
| [snapshot-archive-20261102-1](https://snapshot.morph.network/mainnet/snapshot-archive-20261102-1.tar.gz) | 26323195 | 26316305 | 29167181 |
| [snapshot-20261102-1](https://snapshot.morph.network/mainnet/snapshot-20261102-1.tar.gz) | 26323195 | 26316305 | 29167181 |
| [snapshot-archive-reth-20261102-1](https://snapshot.morph.network/mainnet/snapshot-archive-reth-20261102-1.tar.gz) | 26323195 | 26316305 | 29167181 |
| [snapshot-archive-20261017-1](https://snapshot.morph.network/mainnet/snapshot-archive-20261017-1.tar.gz) | 26208397 | 26205946 | 28394410 |
| [snapshot-20261017-1](https://snapshot.morph.network/mainnet/snapshot-20261017-1.tar.gz) | 26208397 | 26205946 | 28394410 |
| [snapshot-archive-reth-20261017-1](https://snapshot.morph.network/mainnet/snapshot-archive-reth-20261017-1.tar.gz) | 26208397 | 26205946 | 28394410 |

**For hoodi testnet**:

| Snapshot Name                                                                       | Derivation Start Height | L1 Msg Start Height | L2 Base Height |
|:------------------------------------------------------------------------------------|:------------------------|:--------------------|:---------------|
| [snapshot-archive-20261115-1](https://snapshot.morph.network/hoodi/snapshot-archive-20261115-1.tar.gz) | 4017123 | 3931800 | 11729740 |
| [snapshot-20261115-1](https://snapshot.morph.network/hoodi/snapshot-20261115-1.tar.gz) | 4017123 | 3931800 | 11729740 |
| [snapshot-archive-reth-20261115-1](https://snapshot.morph.network/hoodi/snapshot-archive-reth-20261115-1.tar.gz) | 4017123 | 3931800 | 11729740 |
| [snapshot-archive-20261101-1](https://snapshot.morph.network/hoodi/snapshot-archive-20261101-1.tar.gz) | 3926103 | 3890049 | 11088654 |
| [snapshot-20261101-1](https://snapshot.morph.network/hoodi/snapshot-20261101-1.tar.gz) | 3926103 | 3890049 | 11088654 |
| [snapshot-archive-reth-20261101-1](https://snapshot.morph.network/hoodi/snapshot-archive-reth-20261101-1.tar.gz) | 3926103 | 3890049 | 11088654 |
| [snapshot-archive-20261015-1](https://snapshot.morph.network/hoodi/snapshot-archive-20261015-1.tar.gz) | 3817710 | 3815546 | 10322641 |
| [snapshot-20261015-1](https://snapshot.morph.network/hoodi/snapshot-20261015-1.tar.gz) | 3817710 | 3815546 | 10322641 |
| [snapshot-archive-reth-20261015-1](https://snapshot.morph.network/hoodi/snapshot-archive-reth-20261015-1.tar.gz) | 3817710 | 3815546 | 10322640 |

## Verifying Snapshot Integrity

The `Makefile` download and `quickstart-*` targets automatically fetch the `.sha256` checksum file alongside each snapshot and verify it before extraction (set `SKIP_SHA256_CHECK=1` to bypass). For manual downloads, compute the hash and compare it against the `.sha256` file:

```bash
sha256sum snapshot.tar.gz
# or
shasum -a 256 snapshot.tar.gz
# or
openssl dgst -sha256 snapshot.tar.gz
```

## Documentation

For detailed information on Morph and its ecosystem, refer to the official documentation:

- [Morph Documentation](https://docs.morph.network/)
