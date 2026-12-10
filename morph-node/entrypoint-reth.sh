#!/bin/sh
set -eu

# Reth execution-client entrypoint. Mirrors entrypoint-geth.sh but launches
# morph-reth instead of geth. The two clients use DIFFERENT snapshots (see the
# README snapshot table): reth snapshots pack a reth-data/ tree (db, static_files,
# rocksdb, morph), whereas geth snapshots pack a geth/ chaindata tree.

RETH_BIN=${RETH_BINARY:-morph-reth}
RETH_DATADIR=${RETH_DATADIR:-./db}
JWT_PATH=${JWT_SECRET_PATH:-/jwt-secret.txt}
# mainnet | hoodi (selects the built-in chain spec).
RETH_CHAIN=${RETH_CHAIN:-mainnet}
# Directory reth writes its rotating log files into.
LOG_DIR=${LOG_DIR:-${RETH_DATADIR}/logs}
RETH_LOG_FILTER=${RETH_LOG_FILTER:-info}
# Exposed RPC namespaces. Note: morph-reth v1.5.0 exposes morph_ unconditionally
# and rejects "morph" in --http.api/--ws.api; once upgrading past v1.5.0 (PR #241),
# append ",morph" via RETH_HTTP_API / RETH_WS_API in .env/.env_hoodi.
RETH_HTTP_API=${RETH_HTTP_API:-web3,debug,eth,txpool,net,trace}
RETH_WS_API=${RETH_WS_API:-web3,debug,eth,txpool,net,trace}
# Optional historical proof index for prover-facing nodes.
RETH_PROOFS_HISTORY=${RETH_PROOFS_HISTORY:-false}
RETH_PROOFS_WINDOW=${RETH_PROOFS_WINDOW:-}
RETH_PROOF_PERMITS=${RETH_PROOF_PERMITS:-}
# Optional extra flags passed verbatim to `morph-reth node`.
RETH_EXTRA_FLAGS=${RETH_EXTRA_FLAGS:-}
# static-nodes.json (JSON array of enode URLs). Its entries are joined with commas
# and passed to --trusted-peers so reth dials the Morph boot nodes directly
# (discovery is disabled below).
STATIC_NODES_FILE=${STATIC_NODES_FILE:-}

if [ ! -f "${JWT_PATH}" ]; then
    echo "Error: jwt-secret.txt not found at ${JWT_PATH}." >&2
    echo "Please create it before starting the service." >&2
    exit 1
fi

mkdir -p "${LOG_DIR}"

# Optional historical proofs initialization (idempotent). Mainnet and Hoodi
# genesis blocks predate the Jade (ZK-trie -> MPT) fork, so proof history must
# only be anchored on a restored post-Jade paired snapshot, never an empty DB.
#
# The first `proofs init` copies the full state at the current tip into the proof
# DB and can take a long time on mainnet (progress/ETA logged as "Processed
# entries"). It commits in batches, resumes after an interruption as long as the
# chain tip has not moved, and exits promptly on SIGTERM/SIGINT. Run it in the
# background and forward stop signals: as PID 1 in Docker this shell would
# otherwise ignore SIGTERM until SIGKILL, and in binary mode a stop signal would
# kill only this shell and leave the init process running as an orphan.
if [ "${RETH_PROOFS_HISTORY}" = "true" ]; then
    if [ ! -d "${RETH_DATADIR}/db" ]; then
        echo "Error: RETH_PROOFS_HISTORY=true requires an existing post-Jade DB at ${RETH_DATADIR}/db." >&2
        echo "Restore a paired reth snapshot before enabling historical proofs." >&2
        exit 1
    fi
    INIT_PID=""
    STOP_SIGNAL=""
    trap 'STOP_SIGNAL=TERM; [ -z "${INIT_PID}" ] || kill -TERM "${INIT_PID}" 2>/dev/null || true' TERM
    trap 'STOP_SIGNAL=INT; [ -z "${INIT_PID}" ] || kill -INT "${INIT_PID}" 2>/dev/null || true' INT
    echo "Running morph-reth proofs init (no-op if already initialized)..."
    "${RETH_BIN}" proofs init \
        --chain "${RETH_CHAIN}" \
        --datadir "${RETH_DATADIR}" \
        --log.file.directory "${LOG_DIR}" &
    INIT_PID=$!
    # Forward a stop signal that arrived before INIT_PID was known.
    [ -z "${STOP_SIGNAL}" ] || kill -"${STOP_SIGNAL}" "${INIT_PID}" 2>/dev/null || true
    INIT_RC=0
    while kill -0 "${INIT_PID}" 2>/dev/null; do
        # wait returns early (>128) when a trapped signal arrives; keep waiting for init to exit.
        wait "${INIT_PID}" && INIT_RC=0 || INIT_RC=$?
    done
    trap - TERM INT
    if [ -n "${STOP_SIGNAL}" ]; then
        echo "morph-reth proofs init interrupted by SIG${STOP_SIGNAL}; it resumes on the next start." >&2
        if [ "${STOP_SIGNAL}" = "INT" ]; then exit 130; fi
        exit 143
    fi
    if [ "${INIT_RC}" -ne 0 ]; then
        echo "Error: morph-reth proofs init failed (exit ${INIT_RC})." >&2
        exit "${INIT_RC}"
    fi
fi

# Parse static-nodes.json (a JSON array of "enode://..." strings) into a single
# comma-separated list for --trusted-peers. No jq dependency: strip everything
# that isn't part of an enode URL, then squeeze the newlines into commas.
TRUSTED_PEERS=""
if [ -n "${STATIC_NODES_FILE}" ] && [ -f "${STATIC_NODES_FILE}" ]; then
    TRUSTED_PEERS=$(grep -o 'enode://[^"]*' "${STATIC_NODES_FILE}" 2>/dev/null | paste -sd, - || true)
fi

set -- "${RETH_BIN}" node \
  --chain "${RETH_CHAIN}" \
  --datadir "${RETH_DATADIR}" \
  --ipcdisable \
  --http \
  --http.addr 0.0.0.0 \
  --http.port 8545 \
  --http.corsdomain '*' \
  --http.api "${RETH_HTTP_API}" \
  --ws \
  --ws.addr 0.0.0.0 \
  --ws.port 8546 \
  --ws.origins '*' \
  --ws.api "${RETH_WS_API}" \
  --authrpc.addr 0.0.0.0 \
  --authrpc.port 8551 \
  --authrpc.jwtsecret "${JWT_PATH}" \
  --disable-discovery \
  --nat none \
  --metrics 0.0.0.0:6060 \
  --log.file.directory "${LOG_DIR}" \
  --log.file.filter "${RETH_LOG_FILTER}"

if [ "${RETH_PROOFS_HISTORY}" = "true" ]; then
    set -- "$@" --proofs-history
    if [ -n "${RETH_PROOFS_WINDOW}" ]; then
        set -- "$@" --proofs-history.window "${RETH_PROOFS_WINDOW}"
    fi
    if [ -n "${RETH_PROOF_PERMITS}" ]; then
        set -- "$@" --rpc.proof-permits "${RETH_PROOF_PERMITS}"
    fi
fi

# Only append --trusted-peers when we actually resolved some, so an empty/missing
# static-nodes.json doesn't hand reth a bare flag with no value.
if [ -n "${TRUSTED_PEERS}" ]; then
    set -- "$@" --trusted-peers "${TRUSTED_PEERS}"
fi

# Append operator-provided extra flags without pathname globbing.
if [ -n "${RETH_EXTRA_FLAGS}" ]; then
    set -f
    # shellcheck disable=SC2086
    set -- "$@" ${RETH_EXTRA_FLAGS}
    set +f
fi

exec "$@"
