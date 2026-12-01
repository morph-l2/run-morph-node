#!/bin/sh
set -eu

# Usage: run-binary.sh <env-file> [override-env-file]
#   env-file: .env | .env_hoodi
#   override-env-file: optional extra env file layered on top
#
# There is no node/validator mode arg anymore: every node self-verifies. For the
# former validator behavior, set DERIVATION_VERIFY_MODE=layer1 in the env file
# (or use `make run-validator-binary`, which sets it for you).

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

GETH_BINARY=${GETH_BINARY:-./bin/geth}
NODE_BINARY=${NODE_BINARY:-./bin/morphnode}
GETH_READY_TIMEOUT=${GETH_READY_TIMEOUT:-120}

# Check binaries
if [ ! -x "${GETH_BINARY}" ]; then
    echo "Error: geth binary not found or not executable at ${GETH_BINARY}" >&2
    echo "Run 'make build-geth' or place the binary in ./bin/." >&2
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

# Ensure data directories exist
mkdir -p "${MORPH_HOME}/geth-data"
mkdir -p "${MORPH_HOME}/node-data"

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
# geth and wait for DB/trie cache flush.
cleanup() {
    exit_code=${1:-0}
    if [ "${CLEANED_UP}" -eq 1 ]; then
        return
    fi
    CLEANED_UP=1
    echo ""
    echo "Stopping morphnode and geth gracefully..."
    if [ -n "${NODE_PID:-}" ] && kill -0 "${NODE_PID}" 2>/dev/null; then
        kill -TERM "${NODE_PID}" 2>/dev/null || true
        wait_for_pid_exit "${NODE_PID}" 60 || true
    fi
    if [ -n "${GETH_PID:-}" ] && kill -0 "${GETH_PID}" 2>/dev/null; then
        kill -TERM "${GETH_PID}" 2>/dev/null || true
        wait_for_pid_exit "${GETH_PID}" 120 || true
    fi
    rm -f .geth.pid .node.pid
    exit "${exit_code}"
}
trap 'cleanup 0' INT TERM

# Validate entrypoint file
case "${GETH_ENTRYPOINT_FILE}" in
    ./entrypoint-geth.sh) ;;
    *)
        echo "Error: invalid GETH_ENTRYPOINT_FILE: ${GETH_ENTRYPOINT_FILE}" >&2
        exit 1
        ;;
esac

# Start geth
echo "Starting geth..."
GETH_BINARY="${GETH_BINARY}" \
GETH_DATADIR="${MORPH_HOME}/geth-data" \
JWT_SECRET_PATH="${JWT_SECRET_FILE}" \
MORPH_FLAG="${MORPH_FLAG}" \
sh "${GETH_ENTRYPOINT_FILE}" &
GETH_PID=$!
echo "${GETH_PID}" > .geth.pid

# Wait for geth engine RPC (port 8551)
echo "Waiting for geth engine RPC (port 8551, timeout ${GETH_READY_TIMEOUT}s)..."
elapsed=0
while [ "${elapsed}" -lt "${GETH_READY_TIMEOUT}" ]; do
    if is_port_open 8551; then
        echo "Geth is ready."
        break
    fi
    if ! kill -0 "${GETH_PID}" 2>/dev/null; then
        echo "Error: geth process exited unexpectedly. Check ${MORPH_HOME}/geth-data/geth.log." >&2
        rm -f .geth.pid
        exit 1
    fi
    sleep 1
    elapsed=$((elapsed + 1))
done

if ! is_port_open 8551; then
    echo "Error: geth did not become ready within ${GETH_READY_TIMEOUT} seconds." >&2
    cleanup 1
fi

# Start morphnode
echo "Starting morphnode..."
NODE_BINARY="${NODE_BINARY}" \
NODE_HOME="${MORPH_HOME}/node-data" \
JWT_SECRET_PATH="${JWT_SECRET_FILE}" \
NODE_EXTRA_FLAGS="${NODE_EXTRA_FLAGS:-}" \
sh ./entrypoint-node.sh &
NODE_PID=$!
echo "${NODE_PID}" > .node.pid

# Catch immediate startup errors (bad config, missing RPC, permission errors)
sleep 2
if ! kill -0 "${NODE_PID}" 2>/dev/null; then
    echo "Error: morphnode exited immediately after startup. Check ${MORPH_HOME}/node-data/node.log." >&2
    cleanup 1
fi

echo ""
echo "========================================="
echo "  geth PID:      ${GETH_PID}"
echo "  morphnode PID: ${NODE_PID}"
echo "  geth log:      ${MORPH_HOME}/geth-data/geth.log"
echo "  node log:      ${MORPH_HOME}/node-data/node.log"
echo "========================================="
echo "Press Ctrl+C to stop both processes."
echo ""

while kill -0 "${GETH_PID}" 2>/dev/null && kill -0 "${NODE_PID}" 2>/dev/null; do
    sleep 2
done

# Give `make stop-binary` a moment to clear PID files during a deliberate shutdown
sleep 1
if ! kill -0 "${NODE_PID}" 2>/dev/null; then
    if [ ! -f .node.pid ]; then
        wait "${GETH_PID}" 2>/dev/null || true
        exit 0
    fi
    echo "Error: morphnode (PID ${NODE_PID}) exited unexpectedly. Check ${MORPH_HOME}/node-data/node.log." >&2
    cleanup 1
fi

if ! kill -0 "${GETH_PID}" 2>/dev/null; then
    if [ ! -f .geth.pid ]; then
        wait "${NODE_PID}" 2>/dev/null || true
        exit 0
    fi
    echo "Error: geth (PID ${GETH_PID}) exited unexpectedly. Check ${MORPH_HOME}/geth-data/geth.log." >&2
    cleanup 1
fi
