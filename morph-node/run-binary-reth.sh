#!/bin/sh
set -eu

# Usage: run-binary-reth.sh <env-file> [override-env-file]
#   env-file: .env | .env_hoodi
#   override-env-file: optional extra env file layered on top
#
# Binary-mode launcher for the reth execution client + morphnode. Mirrors
# run-binary.sh but starts morph-reth instead of geth. Reth uses a separate
# snapshot and data dir (${RETH_HOME}/reth-data); node-data is shared by default.

ENV_FILE=${1:-.env}
OVERRIDE_ENV_FILE=${2:-}

# Load env files (supports relative and absolute paths).
# Base env-file respects pre-existing caller environment variables (matching
# `docker compose --env-file` precedence); an explicit override-env-file layers on top.
load_env_file() {
    file=$1
    override=$2
    case "${file}" in
        /*|./*|../*) env_path="${file}" ;;
        *)           env_path="./${file}" ;;
    esac
    if [ ! -f "${env_path}" ]; then
        echo "Error: env file not found: ${env_path}" >&2
        exit 1
    fi
    if [ "${override}" = "1" ]; then
        set -a
        # shellcheck source=/dev/null
        . "${env_path}"
        set +a
        return
    fi
    while IFS= read -r line || [ -n "${line}" ]; do
        line=$(printf '%s' "${line}" | tr -d '\r')
        trimmed=$(printf '%s' "${line}" | sed 's/^[[:space:]]*//')
        case "${trimmed}" in
            ""|\#*) continue ;;
        esac
        case "${trimmed}" in
            *=*)
                key=${trimmed%%=*}
                val=${trimmed#*=}
                case "${key}" in
                    *[!A-Za-z0-9_]*|[0-9]*|"") continue ;;
                esac
                if eval "[ \"\${${key}+set}\" = set ]"; then
                    continue
                fi
                case "${val}" in
                    \'*\')
                        val=${val#\'}
                        val=${val%\'}
                        eval "${key}=\${val}"
                        ;;
                    \"*\")
                        eval "${key}=${val}"
                        ;;
                    *)
                        set -f
                        eval "${key}=\"${val}\""
                        set +f
                        ;;
                esac
                eval "export ${key}"
                ;;
        esac
    done < "${env_path}"
}

load_env_file "${ENV_FILE}" 0
if [ -n "${OVERRIDE_ENV_FILE}" ]; then
    load_env_file "${OVERRIDE_ENV_FILE}" 1
fi

RETH_BINARY=${RETH_BINARY:-./bin/morph-reth}
NODE_BINARY=${NODE_BINARY:-./bin/morphnode}
# Seconds to wait for the engine RPC (port 8551); 0 waits indefinitely. A crashed
# process is detected within a second either way. With RETH_PROOFS_HISTORY=true the
# first start runs `morph-reth proofs init` before the port opens, which can take far
# longer than a normal startup on mainnet, so the default there is no limit.
if [ "${RETH_PROOFS_HISTORY:-false}" = "true" ]; then
    RETH_READY_TIMEOUT=${RETH_READY_TIMEOUT:-0}
else
    RETH_READY_TIMEOUT=${RETH_READY_TIMEOUT:-120}
fi
case "${RETH_READY_TIMEOUT}" in
    ''|*[!0-9]*)
        echo "Error: RETH_READY_TIMEOUT must be a non-negative integer (got '${RETH_READY_TIMEOUT}')." >&2
        exit 1
        ;;
esac

# Check binaries
if [ ! -x "${RETH_BINARY}" ]; then
    echo "Error: morph-reth binary not found or not executable at ${RETH_BINARY}" >&2
    echo "Run 'make download-reth-binary' (Linux) or 'make build-reth' to obtain it." >&2
    exit 1
fi

if [ ! -x "${NODE_BINARY}" ]; then
    echo "Error: morphnode binary not found or not executable at ${NODE_BINARY}" >&2
    echo "Run 'make build-morphnode' or place the binary in ./bin/." >&2
    exit 1
fi

# Validate required node settings early
if [ -z "${L1_ETH_RPC:-}" ]; then
    echo "Error: L1_ETH_RPC is empty in ${ENV_FILE}. Set a valid L1 execution RPC URL." >&2
    exit 1
fi

if [ -z "${L1_BEACON_CHAIN_RPC:-}" ]; then
    echo "Error: L1_BEACON_CHAIN_RPC is empty in ${ENV_FILE}. Set a valid L1 Beacon REST API URL." >&2
    exit 1
fi

if [ -z "${RETH_DERIVATION_START_HEIGHT:-}" ] || [ -z "${RETH_L1_MSG_START_HEIGHT:-}" ] || [ -z "${RETH_L2_BASE_HEIGHT:-}" ]; then
    echo "Error: RETH_DERIVATION_START_HEIGHT, RETH_L1_MSG_START_HEIGHT, and RETH_L2_BASE_HEIGHT must be set in ${ENV_FILE}." >&2
    exit 1
fi

# Ensure data and log directories exist
mkdir -p "${RETH_HOME}/reth-data/logs"
mkdir -p "${RETH_HOME}/node-data"

case "${RETH_CHAIN:-mainnet}" in
    mainnet) RETH_LOG_SUBDIR="2818/" ;;
    hoodi)   RETH_LOG_SUBDIR="2910/" ;;
    *)       RETH_LOG_SUBDIR="" ;;
esac

# Portable TCP readiness check (does not require netcat on minimal hosts)
is_port_open() {
    port=$1
    if command -v nc >/dev/null 2>&1; then
        nc -z localhost "${port}" 2>/dev/null
        return $?
    elif command -v bash >/dev/null 2>&1; then
        bash -c "exec 3<>/dev/tcp/127.0.0.1/${port}" 2>/dev/null
        return $?
    elif command -v curl >/dev/null 2>&1; then
        curl -s --connect-timeout 1 "http://127.0.0.1:${port}" >/dev/null 2>&1
        rc=$?
        # HTTP 401/403/405 still returns 0; exit code 7 means connection refused
        [ "${rc}" -ne 7 ] && [ "${rc}" -ne 28 ]
        return $?
    elif command -v python3 >/dev/null 2>&1; then
        python3 -c "import socket, sys; s = socket.create_connection(('127.0.0.1', int(sys.argv[1])), 1); s.close()" "${port}" 2>/dev/null
        return $?
    else
        echo "Error: none of nc, bash, curl, or python3 is available to probe port ${port}." >&2
        return 1
    fi
}

wait_for_pid_exit() {
    pid=$1
    timeout=$2
    elapsed=0
    while kill -0 "${pid}" 2>/dev/null; do
        if [ "${elapsed}" -ge "${timeout}" ]; then
            echo "Warning: PID ${pid} did not exit within ${timeout}s." >&2
            return 1
        fi
        sleep 1
        elapsed=$((elapsed + 1))
    done
    return 0
}

CLEANED_UP=0
# Graceful shutdown: stop morphnode first so Engine API calls cease, then stop
# morph-reth and wait for MDBX/static files to flush cleanly.
cleanup() {
    exit_code=${1:-0}
    if [ "${CLEANED_UP}" -eq 1 ]; then
        return
    fi
    CLEANED_UP=1
    echo ""
    echo "Stopping morphnode and morph-reth gracefully..."
    if [ -n "${NODE_PID:-}" ] && kill -0 "${NODE_PID}" 2>/dev/null; then
        kill -TERM "${NODE_PID}" 2>/dev/null || true
        wait_for_pid_exit "${NODE_PID}" 60 || true
    fi
    if [ -n "${RETH_PID:-}" ] && kill -0 "${RETH_PID}" 2>/dev/null; then
        kill -TERM "${RETH_PID}" 2>/dev/null || true
        wait_for_pid_exit "${RETH_PID}" 120 || true
    fi
    rm -f .reth.pid .node.pid
    exit "${exit_code}"
}
trap 'cleanup 0' INT TERM

# Validate entrypoint file
case "${RETH_ENTRYPOINT_FILE}" in
    ./entrypoint-reth.sh) ;;
    *)
        echo "Error: invalid RETH_ENTRYPOINT_FILE: ${RETH_ENTRYPOINT_FILE}" >&2
        exit 1
        ;;
esac

# Start reth
echo "Starting morph-reth..."
RETH_BINARY="${RETH_BINARY}" \
RETH_DATADIR="${RETH_HOME}/reth-data" \
LOG_DIR="${RETH_HOME}/reth-data/logs" \
RETH_LOG_FILTER="${RETH_LOG_FILTER:-info}" \
RETH_HTTP_API="${RETH_HTTP_API:-web3,debug,eth,txpool,net,trace}" \
RETH_WS_API="${RETH_WS_API:-web3,debug,eth,txpool,net,trace}" \
RETH_PROOFS_HISTORY="${RETH_PROOFS_HISTORY:-false}" \
RETH_PROOFS_WINDOW="${RETH_PROOFS_WINDOW:-}" \
RETH_PROOF_PERMITS="${RETH_PROOF_PERMITS:-}" \
RETH_EXTRA_FLAGS="${RETH_EXTRA_FLAGS:-}" \
JWT_SECRET_PATH="${JWT_SECRET_FILE}" \
RETH_CHAIN="${RETH_CHAIN}" \
STATIC_NODES_FILE="${RETH_HOME}/reth-data/static-nodes.json" \
sh "${RETH_ENTRYPOINT_FILE}" &
RETH_PID=$!
echo "${RETH_PID}" > .reth.pid

# Wait for reth engine RPC (port 8551)
if [ "${RETH_READY_TIMEOUT}" -gt 0 ]; then
    echo "Waiting for reth engine RPC (port 8551, timeout ${RETH_READY_TIMEOUT}s)..."
else
    echo "Waiting for reth engine RPC (port 8551, no timeout)..."
fi
if [ "${RETH_PROOFS_HISTORY:-false}" = "true" ]; then
    echo "RETH_PROOFS_HISTORY=true: 'morph-reth proofs init' runs before the port opens and can take a long time on first start (progress is logged as 'Processed entries')."
fi
elapsed=0
while [ "${RETH_READY_TIMEOUT}" -eq 0 ] || [ "${elapsed}" -lt "${RETH_READY_TIMEOUT}" ]; do
    if is_port_open 8551; then
        echo "Reth is ready."
        break
    fi
    if ! kill -0 "${RETH_PID}" 2>/dev/null; then
        echo "Error: reth process exited unexpectedly. Check ${RETH_HOME}/reth-data/logs/${RETH_LOG_SUBDIR}reth.log." >&2
        rm -f .reth.pid
        exit 1
    fi
    sleep 1
    elapsed=$((elapsed + 1))
    if [ $((elapsed % 60)) -eq 0 ]; then
        echo "Still waiting for reth engine RPC (${elapsed}s elapsed)..."
    fi
done

if ! is_port_open 8551; then
    echo "Error: reth did not become ready within ${RETH_READY_TIMEOUT} seconds." >&2
    cleanup 1
fi

# Start morphnode.
# Reth uses a separate snapshot from geth with its own heights (RETH_*). entrypoint-node.sh
# prefers MORPH_NODE_* over the shared DERIVATION_*/L1_MSG_*/L2_BASE_* vars, so pass the
# reth heights explicitly as MORPH_NODE_* to override the (geth) shared values.
echo "Starting morphnode..."
NODE_BINARY="${NODE_BINARY}" \
NODE_HOME="${RETH_HOME}/node-data" \
JWT_SECRET_PATH="${JWT_SECRET_FILE}" \
MORPH_NODE_DERIVATION_START_HEIGHT="${RETH_DERIVATION_START_HEIGHT}" \
MORPH_NODE_DERIVATION_BASE_HEIGHT="${RETH_L2_BASE_HEIGHT}" \
MORPH_NODE_SYNC_START_HEIGHT="${RETH_L1_MSG_START_HEIGHT}" \
NODE_EXTRA_FLAGS="${NODE_EXTRA_FLAGS:-}" \
sh ./entrypoint-node.sh &
NODE_PID=$!
echo "${NODE_PID}" > .node.pid

# Catch immediate startup errors (bad config, missing RPC, permission errors)
sleep 2
if ! kill -0 "${NODE_PID}" 2>/dev/null; then
    echo "Error: morphnode exited immediately after startup. Check ${RETH_HOME}/node-data/node.log." >&2
    cleanup 1
fi

echo ""
echo "========================================="
echo "  reth PID:      ${RETH_PID}"
echo "  morphnode PID: ${NODE_PID}"
echo "  reth logs:     ${RETH_HOME}/reth-data/logs/${RETH_LOG_SUBDIR}reth.log"
echo "  node log:      ${RETH_HOME}/node-data/node.log"
echo "========================================="
echo "Press Ctrl+C to stop both processes."
echo ""

while kill -0 "${RETH_PID}" 2>/dev/null && kill -0 "${NODE_PID}" 2>/dev/null; do
    sleep 2
done

# Give `make stop-binary` a moment to clear PID files during a deliberate shutdown
sleep 1
if ! kill -0 "${NODE_PID}" 2>/dev/null; then
    if [ ! -f .node.pid ]; then
        wait "${RETH_PID}" 2>/dev/null || true
        exit 0
    fi
    echo "Error: morphnode (PID ${NODE_PID}) exited unexpectedly. Check ${RETH_HOME}/node-data/node.log." >&2
    cleanup 1
fi

if ! kill -0 "${RETH_PID}" 2>/dev/null; then
    if [ ! -f .reth.pid ]; then
        wait "${NODE_PID}" 2>/dev/null || true
        exit 0
    fi
    echo "Error: morph-reth (PID ${RETH_PID}) exited unexpectedly. Check ${RETH_HOME}/reth-data/logs/${RETH_LOG_SUBDIR}reth.log." >&2
    cleanup 1
fi
