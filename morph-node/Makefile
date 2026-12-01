include .env

# Capture mainnet paths, container names, and snapshot names before .env_hoodi overwrites them (:= forces immediate expansion)
MORPH_HOME_MAINNET := $(MORPH_HOME)
RETH_HOME_MAINNET := $(RETH_HOME)
JWT_SECRET_FILE_MAINNET := $(JWT_SECRET_FILE)
MAINNET_SNAPSHOT_NAME := $(MAINNET_SNAPSHOT_NAME)
MAINNET_RETH_SNAPSHOT_NAME := $(MAINNET_RETH_SNAPSHOT_NAME)
RETH_CONTAINER_NAME_MAINNET := $(RETH_CONTAINER_NAME)
RETH_NODE_CONTAINER_NAME_MAINNET := $(RETH_NODE_CONTAINER_NAME)

include .env_hoodi

MORPH_HOME_HOODI := $(MORPH_HOME)
RETH_HOME_HOODI := $(RETH_HOME)
JWT_SECRET_FILE_HOODI := $(JWT_SECRET_FILE)
RETH_CONTAINER_NAME_HOODI := $(RETH_CONTAINER_NAME)
RETH_NODE_CONTAINER_NAME_HOODI := $(RETH_NODE_CONTAINER_NAME)

# Prefer Docker Compose v2 (`docker compose`) and fall back to legacy `docker-compose`.
COMPOSE ?= $(shell docker compose version >/dev/null 2>&1 && echo "docker compose" || echo "docker-compose")

# morph-reth version to build/download/run. Keep this in sync with the image tag in
# docker-compose.reth.yml (v$(RETH_VERSION)) and the morph-reth git submodule.
# Override on the command line, e.g. `make build-reth RETH_VERSION=1.6.0`.
RETH_VERSION ?= 1.5.0
# Cargo build profile for `make build-reth` (matches morph-reth Dockerfile & GitHub Releases).
RETH_BUILD_PROFILE ?= profiling

# Set SKIP_SHA256_CHECK=1 to bypass snapshot checksum verification if needed.
SKIP_SHA256_CHECK ?= 0

.PHONY: generate-jwt generate-jwt-hoodi \
	run-node run-hoodi-node stop-node rm-node \
	run-reth-node run-hoodi-reth-node stop-reth-node rm-reth-node \
	stop-hoodi-reth-node rm-hoodi-reth-node \
	run-validator run-hoodi-validator stop-validator rm-validator \
	run-reth-validator run-hoodi-reth-validator stop-reth-validator rm-reth-validator \
	stop-hoodi-reth-validator rm-hoodi-reth-validator \
	submodule-init set-versions \
	build-geth build-morphnode build-reth download-reth-binary build build-reth-all \
	run-node-binary run-hoodi-node-binary \
	run-validator-binary run-hoodi-validator-binary \
	run-reth-node-binary run-hoodi-reth-node-binary \
	run-reth-validator-binary run-hoodi-reth-validator-binary \
	stop-binary \
	clean-mainnet-binary clean-hoodi-binary clean-mainnet-reth clean-hoodi-reth \
	quickstart-hoodi-node quickstart-hoodi-node-binary \
	quickstart-mainnet-node quickstart-mainnet-node-binary \
	quickstart-hoodi-reth-node quickstart-hoodi-reth-node-binary \
	quickstart-mainnet-reth-node quickstart-mainnet-reth-node-binary \
	download-and-decompress-mainnet-snapshot download-and-decompress-hoodi-snapshot \
	download-and-decompress-mainnet-reth-snapshot download-and-decompress-hoodi-reth-snapshot \
	download-and-decompress-mainnet-mpt-snapshot download-and-decompress-hoodi-mpt-snapshot

generate-jwt:
	@mkdir -p "$$(dirname "$(JWT_SECRET_FILE_MAINNET)")"
	@[ -f "$(JWT_SECRET_FILE_MAINNET)" ] || (echo "Generating $(JWT_SECRET_FILE_MAINNET)..." && openssl rand -hex 32 > "$(JWT_SECRET_FILE_MAINNET)" && echo "$(JWT_SECRET_FILE_MAINNET) created.")

generate-jwt-hoodi:
	@mkdir -p "$$(dirname "$(JWT_SECRET_FILE_HOODI)")"
	@[ -f "$(JWT_SECRET_FILE_HOODI)" ] || (echo "Generating $(JWT_SECRET_FILE_HOODI)..." && openssl rand -hex 32 > "$(JWT_SECRET_FILE_HOODI)" && echo "$(JWT_SECRET_FILE_HOODI) created.")

## node management (geth)
run-node: generate-jwt
	@echo "You are about to run a Mainnet node."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	@mkdir -p "$(MORPH_HOME_MAINNET)/geth-data" "$(MORPH_HOME_MAINNET)/node-data/data"
	MORPH_UID=$$(id -u) MORPH_GID=$$(id -g) $(COMPOSE) --env-file .env up -d node

run-hoodi-node: generate-jwt-hoodi
	@echo "You are about to run a Hoodi node."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	@mkdir -p "$(MORPH_HOME_HOODI)/geth-data" "$(MORPH_HOME_HOODI)/node-data/data"
	MORPH_UID=$$(id -u) MORPH_GID=$$(id -g) $(COMPOSE) --env-file .env_hoodi up -d node

stop-node:
	@docker stop morph-node 2>/dev/null || true
	docker stop morph-geth

rm-node:
	docker rm morph-node morph-geth

## reth node management (morph-reth uses a SEPARATE snapshot — see the README
## snapshot table — and its own reth-data dir).
run-reth-node: generate-jwt
	@echo "You are about to run a Mainnet node with the reth execution client."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	@mkdir -p "$(RETH_HOME_MAINNET)/reth-data/logs" "$(RETH_HOME_MAINNET)/node-data/data"
	RETH_UID=$$(id -u) RETH_GID=$$(id -g) $(COMPOSE) -f docker-compose.reth.yml --env-file .env up -d node

run-hoodi-reth-node: generate-jwt-hoodi
	@echo "You are about to run a Hoodi node with the reth execution client."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	@mkdir -p "$(RETH_HOME_HOODI)/reth-data/logs" "$(RETH_HOME_HOODI)/node-data/data"
	RETH_UID=$$(id -u) RETH_GID=$$(id -g) $(COMPOSE) -f docker-compose.reth.yml --env-file .env_hoodi up -d node

stop-reth-node:
	@docker stop $(RETH_NODE_CONTAINER_NAME_MAINNET) 2>/dev/null || true
	docker stop $(RETH_CONTAINER_NAME_MAINNET)

rm-reth-node:
	docker rm $(RETH_NODE_CONTAINER_NAME_MAINNET) $(RETH_CONTAINER_NAME_MAINNET)

stop-hoodi-reth-node:
	@docker stop $(RETH_NODE_CONTAINER_NAME_HOODI) 2>/dev/null || true
	docker stop $(RETH_CONTAINER_NAME_HOODI)

rm-hoodi-reth-node:
	docker rm $(RETH_NODE_CONTAINER_NAME_HOODI) $(RETH_CONTAINER_NAME_HOODI)

## Validator commands, kept for backward compatibility. A "validator" is now just
## the single node run in layer1 batch-verification mode (--derivation.verify-mode=layer1:
## pull the L1 beacon blob and derive via the engine). There is no separate validator
## container anymore, so stop/rm operate on the same morph-node container.
## Requires a working L1_BEACON_CHAIN_RPC in the env file.
run-validator: generate-jwt
	@echo "You are about to run a Mainnet node in validator mode (--derivation.verify-mode=layer1)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	@mkdir -p "$(MORPH_HOME_MAINNET)/geth-data" "$(MORPH_HOME_MAINNET)/node-data/data"
	MORPH_UID=$$(id -u) MORPH_GID=$$(id -g) DERIVATION_VERIFY_MODE=layer1 $(COMPOSE) --env-file .env up -d node

run-hoodi-validator: generate-jwt-hoodi
	@echo "You are about to run a Hoodi node in validator mode (--derivation.verify-mode=layer1)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	@mkdir -p "$(MORPH_HOME_HOODI)/geth-data" "$(MORPH_HOME_HOODI)/node-data/data"
	MORPH_UID=$$(id -u) MORPH_GID=$$(id -g) DERIVATION_VERIFY_MODE=layer1 $(COMPOSE) --env-file .env_hoodi up -d node

stop-validator: stop-node

rm-validator: rm-node

## Validator commands for reth (--derivation.verify-mode=layer1 + morph-reth).
run-reth-validator: generate-jwt
	@echo "You are about to run a Mainnet reth node in validator mode (--derivation.verify-mode=layer1)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	@mkdir -p "$(RETH_HOME_MAINNET)/reth-data/logs" "$(RETH_HOME_MAINNET)/node-data/data"
	RETH_UID=$$(id -u) RETH_GID=$$(id -g) DERIVATION_VERIFY_MODE=layer1 $(COMPOSE) -f docker-compose.reth.yml --env-file .env up -d node

run-hoodi-reth-validator: generate-jwt-hoodi
	@echo "You are about to run a Hoodi reth node in validator mode (--derivation.verify-mode=layer1)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	@mkdir -p "$(RETH_HOME_HOODI)/reth-data/logs" "$(RETH_HOME_HOODI)/node-data/data"
	RETH_UID=$$(id -u) RETH_GID=$$(id -g) DERIVATION_VERIFY_MODE=layer1 $(COMPOSE) -f docker-compose.reth.yml --env-file .env_hoodi up -d node

stop-reth-validator: stop-reth-node

rm-reth-validator: rm-reth-node

stop-hoodi-reth-validator: stop-hoodi-reth-node

rm-hoodi-reth-validator: rm-hoodi-reth-node

## build from source (requires Go / Rust)
submodule-init:
	@echo "Initializing git submodules..."
	cd .. && git submodule update --init --recursive
	@echo "Submodules ready."

# Update submodule versions, docker-compose image tags, Makefile RETH_VERSION, and README in one shot.
# Usage: make set-versions GETH_VERSION=2.2.8 NODE_VERSION=0.6.5 RETH_VERSION=1.5.0
set-versions:
	@if [ -z "$(GETH_VERSION)" ] || [ -z "$(NODE_VERSION)" ] || [ -z "$(RETH_VERSION)" ] || [ "$(origin RETH_VERSION)" = "file" ]; then \
		echo "Usage: make set-versions GETH_VERSION=<x.y.z> NODE_VERSION=<x.y.z> RETH_VERSION=<x.y.z>"; \
		exit 1; \
	fi
	cd .. && git submodule update --init go-ethereum morph morph-reth
	cd ../go-ethereum && git fetch --tags && git checkout morph-v$(GETH_VERSION)
	cd ../morph       && git fetch --tags && git checkout v$(NODE_VERSION)
	cd ../morph-reth  && git fetch --tags && git checkout v$(RETH_VERSION)
	sed 's|go-ethereum:[0-9A-Za-z._-]*|go-ethereum:$(GETH_VERSION)|g; s|morph-l2/node:[0-9A-Za-z._-]*|morph-l2/node:$(NODE_VERSION)|g' docker-compose.yml > docker-compose.yml.tmp && mv docker-compose.yml.tmp docker-compose.yml
	sed 's|morph-reth:v[0-9A-Za-z._-]*|morph-reth:v$(RETH_VERSION)|g; s|morph-l2/node:[0-9A-Za-z._-]*|morph-l2/node:$(NODE_VERSION)|g' docker-compose.reth.yml > docker-compose.reth.yml.tmp && mv docker-compose.reth.yml.tmp docker-compose.reth.yml
	sed 's|^RETH_VERSION ?= .*|RETH_VERSION ?= $(RETH_VERSION)|' Makefile > Makefile.tmp && mv Makefile.tmp Makefile
	sed 's|(default `[^`]*`, kept in sync with the image in|(default `$(RETH_VERSION)`, kept in sync with the image in|' ../README.md > ../README.md.tmp && mv ../README.md.tmp ../README.md
	cd .. && git add go-ethereum morph morph-reth morph-node/docker-compose.yml morph-node/docker-compose.reth.yml morph-node/Makefile README.md
	@echo "Done. Commit with: git commit -m 'chore: bump node=$(NODE_VERSION) geth=$(GETH_VERSION) reth=$(RETH_VERSION)'"

build-geth:
	@if [ -f ./bin/geth ] && [ "$${FORCE_BUILD:-0}" != "1" ]; then \
		echo "geth binary already exists at ./bin/geth, skipping build (set FORCE_BUILD=1 to rebuild)."; \
	else \
		echo "Initializing go-ethereum submodule..."; \
		(cd .. && git submodule update --init --recursive go-ethereum) || { echo "Error: failed to init go-ethereum submodule."; exit 1; }; \
		echo "Building geth from source..."; \
		(cd ../go-ethereum && make geth) || { echo "Error: geth build failed."; exit 1; }; \
		mkdir -p ./bin; \
		cp ../go-ethereum/build/bin/geth ./bin/geth || { echo "Error: failed to copy geth binary to morph-node/bin/geth."; exit 1; }; \
		echo "geth binary copied to morph-node/bin/geth"; \
	fi

build-morphnode:
	@if [ -f ./bin/morphnode ] && [ "$${FORCE_BUILD:-0}" != "1" ]; then \
		echo "morphnode binary already exists at ./bin/morphnode, skipping build (set FORCE_BUILD=1 to rebuild)."; \
	else \
		echo "Initializing morph submodule..."; \
		(cd .. && git submodule update --init --recursive morph) || { echo "Error: failed to init morph submodule."; exit 1; }; \
		echo "Building morphnode from source..."; \
		(cd ../morph/node && make morphnode) || { echo "Error: morphnode build failed."; exit 1; }; \
		mkdir -p ./bin; \
		cp ../morph/node/build/bin/morphnode ./bin/morphnode || { echo "Error: failed to copy morphnode binary to morph-node/bin/morphnode."; exit 1; }; \
		echo "morphnode binary copied to morph-node/bin/morphnode"; \
	fi

## Build morph-reth from the pinned git submodule (requires Rust >= 1.95, libclang-dev, pkg-config).
build-reth:
	@if [ -x ./bin/morph-reth ] && [ "$${FORCE_BUILD:-0}" != "1" ] && ./bin/morph-reth --version 2>/dev/null | head -n1 | grep -qE "Morph-Reth Version: $(RETH_VERSION)([^0-9.]|$$)"; then \
		echo "morph-reth v$(RETH_VERSION) already exists at ./bin/morph-reth, skipping build (set FORCE_BUILD=1 to rebuild)."; \
	else \
		echo "Building morph-reth v$(RETH_VERSION) (profile: $(RETH_BUILD_PROFILE)) from source..."; \
		(cd .. && git submodule update --init morph-reth) || { echo "Error: failed to init morph-reth submodule."; exit 1; }; \
		(cd ../morph-reth && \
			TARGET_SHA=$$(git rev-list -n 1 "v$(RETH_VERSION)" 2>/dev/null || true); \
			CUR_SHA=$$(git rev-parse HEAD); \
			if [ -z "$$TARGET_SHA" ] || [ "$$CUR_SHA" != "$$TARGET_SHA" ]; then \
				echo "Checking out v$(RETH_VERSION)..."; \
				git fetch --tags && git checkout "v$(RETH_VERSION)"; \
			fi) || { echo "Error: failed to checkout morph-reth v$(RETH_VERSION)."; exit 1; }; \
		(cd ../morph-reth && cargo build --profile "$(RETH_BUILD_PROFILE)" --locked --bin morph-reth) || { echo "Error: morph-reth build failed."; exit 1; }; \
		mkdir -p ./bin; \
		cp "../morph-reth/target/$(RETH_BUILD_PROFILE)/morph-reth" ./bin/morph-reth || { echo "Error: failed to copy morph-reth binary to morph-node/bin/morph-reth."; exit 1; }; \
		chmod +x ./bin/morph-reth; \
		echo "morph-reth v$(RETH_VERSION) binary copied to morph-node/bin/morph-reth"; \
	fi

## Download pre-built morph-reth binary from GitHub Releases (Linux x86_64 / aarch64) with SHA-256 verification.
download-reth-binary:
	@if [ -x ./bin/morph-reth ] && [ "$${FORCE_BUILD:-0}" != "1" ] && ./bin/morph-reth --version 2>/dev/null | head -n1 | grep -qE "Morph-Reth Version: $(RETH_VERSION)([^0-9.]|$$)"; then \
		echo "morph-reth v$(RETH_VERSION) already exists at ./bin/morph-reth, skipping download (set FORCE_BUILD=1 to re-download)."; \
	else \
		OS=$$(uname -s); \
		if [ "$$OS" != "Linux" ]; then \
			echo "Error: pre-built morph-reth binaries are only published for Linux (got $$OS). Use 'make build-reth' instead."; \
			exit 1; \
		fi; \
		RAW_ARCH=$$(uname -m); \
		case "$$RAW_ARCH" in \
			x86_64|amd64) ARCH="x86_64-linux" ;; \
			aarch64|arm64) ARCH="aarch64-linux" ;; \
			*) echo "Error: unsupported architecture $$RAW_ARCH. Use 'make build-reth' instead."; exit 1 ;; \
		esac; \
		ARCHIVE="morph-reth-$(RETH_VERSION)-$${ARCH}.tar.gz"; \
		BASE_URL="https://github.com/morph-l2/morph-reth/releases/download/v$(RETH_VERSION)"; \
		TMP_DIR=$$(mktemp -d); \
		trap 'rm -rf "$$TMP_DIR"' EXIT; \
		echo "Downloading $$ARCHIVE from $$BASE_URL..."; \
		if command -v curl >/dev/null 2>&1; then \
			curl -fsSL "$$BASE_URL/$$ARCHIVE" -o "$$TMP_DIR/$$ARCHIVE" || { echo "Error: failed to download $$ARCHIVE."; exit 1; }; \
			curl -fsSL "$$BASE_URL/$$ARCHIVE.sha256" -o "$$TMP_DIR/$$ARCHIVE.sha256" || { echo "Error: failed to download $$ARCHIVE.sha256."; exit 1; }; \
		elif command -v wget >/dev/null 2>&1; then \
			wget -O "$$TMP_DIR/$$ARCHIVE" "$$BASE_URL/$$ARCHIVE" || { echo "Error: failed to download $$ARCHIVE."; exit 1; }; \
			wget -O "$$TMP_DIR/$$ARCHIVE.sha256" "$$BASE_URL/$$ARCHIVE.sha256" || { echo "Error: failed to download $$ARCHIVE.sha256."; exit 1; }; \
		else \
			echo "Error: curl or wget is required."; exit 1; \
		fi; \
		EXPECTED=$$(awk '{print $$1}' "$$TMP_DIR/$$ARCHIVE.sha256"); \
		if command -v sha256sum >/dev/null 2>&1; then \
			ACTUAL=$$(sha256sum "$$TMP_DIR/$$ARCHIVE" | awk '{print $$1}'); \
		elif command -v shasum >/dev/null 2>&1; then \
			ACTUAL=$$(shasum -a 256 "$$TMP_DIR/$$ARCHIVE" | awk '{print $$1}'); \
		else \
			ACTUAL=$$(openssl dgst -sha256 "$$TMP_DIR/$$ARCHIVE" | awk '{print $$NF}'); \
		fi; \
		if [ "$$EXPECTED" != "$$ACTUAL" ]; then \
			echo "Error: SHA-256 mismatch for $$ARCHIVE (expected $$EXPECTED, got $$ACTUAL)."; \
			exit 1; \
		fi; \
		echo "SHA-256 verified ($$ACTUAL). Extracting..."; \
		mkdir -p ./bin; \
		tar -xzf "$$TMP_DIR/$$ARCHIVE" -C ./bin morph-reth || { echo "Error: failed to extract morph-reth."; exit 1; }; \
		chmod +x ./bin/morph-reth; \
		echo "morph-reth v$(RETH_VERSION) installed to morph-node/bin/morph-reth"; \
	fi

build: build-geth build-morphnode
	@echo "All binaries built successfully."

## Build the reth-based binary set (reth + morphnode).
build-reth-all: build-reth build-morphnode
	@echo "All reth binaries built successfully."

## binary mode (geth)
run-node-binary: generate-jwt
	@echo "You are about to run a Mainnet node (binary mode)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	sh ./run-binary.sh .env

run-hoodi-node-binary: generate-jwt-hoodi
	@echo "You are about to run a Hoodi node (binary mode)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	sh ./run-binary.sh .env_hoodi

## Validator commands (binary), kept for backward compatibility = single node with
## --derivation.verify-mode=layer1. MORPH_NODE_DERIVATION_VERIFY_MODE is not set by
## the env files, so it survives sourcing and the entrypoint honors it first.
## Requires L1_BEACON_CHAIN_RPC.
run-validator-binary: generate-jwt
	@echo "You are about to run a Mainnet node in validator mode (--derivation.verify-mode=layer1, binary)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	MORPH_NODE_DERIVATION_VERIFY_MODE=layer1 sh ./run-binary.sh .env

run-hoodi-validator-binary: generate-jwt-hoodi
	@echo "You are about to run a Hoodi node in validator mode (--derivation.verify-mode=layer1, binary)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	MORPH_NODE_DERIVATION_VERIFY_MODE=layer1 sh ./run-binary.sh .env_hoodi

## reth binary mode
run-reth-node-binary: generate-jwt
	@echo "You are about to run a Mainnet node with reth (binary mode)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	sh ./run-binary-reth.sh .env

run-hoodi-reth-node-binary: generate-jwt-hoodi
	@echo "You are about to run a Hoodi node with reth (binary mode)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	sh ./run-binary-reth.sh .env_hoodi

run-reth-validator-binary: generate-jwt
	@echo "You are about to run a Mainnet reth node in validator mode (--derivation.verify-mode=layer1, binary)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	MORPH_NODE_DERIVATION_VERIFY_MODE=layer1 sh ./run-binary-reth.sh .env

run-hoodi-reth-validator-binary: generate-jwt-hoodi
	@echo "You are about to run a Hoodi reth node in validator mode (--derivation.verify-mode=layer1, binary)."
	@{ [ -t 0 ] || { echo "Error: interactive confirmation required (run in a TTY)."; exit 1; }; printf "Continue? [Y/n] "; read confirm; if [ "$$confirm" = "n" ] || [ "$$confirm" = "N" ]; then exit 1; fi; }
	MORPH_NODE_DERIVATION_VERIFY_MODE=layer1 sh ./run-binary-reth.sh .env_hoodi

## Graceful binary shutdown: stop morphnode first, then the execution client, waiting for DB flush.
stop-binary:
	@stop_pid() { \
		pidfile="$$1"; name="$$2"; timeout="$$3"; \
		if [ -f "$$pidfile" ]; then \
			pid=$$(cat "$$pidfile"); \
			if kill -0 "$$pid" 2>/dev/null; then \
				echo "Stopping $$name (PID $$pid)..."; \
				kill -TERM "$$pid" 2>/dev/null || true; \
				elapsed=0; \
				while kill -0 "$$pid" 2>/dev/null && [ "$$elapsed" -lt "$$timeout" ]; do \
					sleep 1; \
					elapsed=$$((elapsed + 1)); \
				done; \
				if kill -0 "$$pid" 2>/dev/null; then \
					echo "Warning: $$name (PID $$pid) still running after $${timeout}s."; \
				else \
					echo "$$name stopped."; \
				fi; \
			else \
				echo "$$name was not running."; \
			fi; \
			rm -f "$$pidfile"; \
		fi; \
	}; \
	stop_pid .node.pid "morphnode" 60; \
	stop_pid .reth.pid "morph-reth" 120; \
	stop_pid .geth.pid "geth" 120

clean-mainnet-binary:
	@echo "Cleaning mainnet geth snapshot data at $(MORPH_HOME_MAINNET) (keeping config)..."
	rm -rf "$(MORPH_HOME_MAINNET)/geth-data/geth" \
		"$(MORPH_HOME_MAINNET)/geth-data/geth.log"
	rm -rf "$(MORPH_HOME_MAINNET)/node-data/data/"* \
		"$(MORPH_HOME_MAINNET)/node-data/node-data" \
		"$(MORPH_HOME_MAINNET)/node-data/node.log"
	mkdir -p "$(MORPH_HOME_MAINNET)/node-data/data"
	@printf '{\n  "height": "0",\n  "round": 0,\n  "step": 0\n}\n' > "$(MORPH_HOME_MAINNET)/node-data/data/priv_validator_state.json"
	@echo "Mainnet snapshot data cleaned."

clean-hoodi-binary:
	@echo "Cleaning hoodi geth snapshot data at $(MORPH_HOME_HOODI) (keeping config)..."
	rm -rf "$(MORPH_HOME_HOODI)/geth-data/geth" \
		"$(MORPH_HOME_HOODI)/geth-data/geth.log"
	rm -rf "$(MORPH_HOME_HOODI)/node-data/data/"* \
		"$(MORPH_HOME_HOODI)/node-data/node-data" \
		"$(MORPH_HOME_HOODI)/node-data/node.log"
	mkdir -p "$(MORPH_HOME_HOODI)/node-data/data"
	@printf '{\n  "height": "0",\n  "round": 0,\n  "step": 0\n}\n' > "$(MORPH_HOME_HOODI)/node-data/data/priv_validator_state.json"
	@echo "Hoodi snapshot data cleaned."

clean-mainnet-reth:
	@echo "Cleaning mainnet reth snapshot data at $(RETH_HOME_MAINNET) (keeping config and static-nodes.json)..."
	rm -rf "$(RETH_HOME_MAINNET)/reth-data/db" \
		"$(RETH_HOME_MAINNET)/reth-data/static_files" \
		"$(RETH_HOME_MAINNET)/reth-data/rocksdb" \
		"$(RETH_HOME_MAINNET)/reth-data/morph" \
		"$(RETH_HOME_MAINNET)/reth-data/historical-proofs" \
		"$(RETH_HOME_MAINNET)/reth-data/exex" \
		"$(RETH_HOME_MAINNET)/reth-data/blobstore" \
		"$(RETH_HOME_MAINNET)/reth-data/txpool-transactions-backup.rlp" \
		"$(RETH_HOME_MAINNET)/reth-data/known-peers.json" \
		"$(RETH_HOME_MAINNET)/reth-data/invalid_block_hooks" \
		"$(RETH_HOME_MAINNET)/reth-data/reth.toml" \
		"$(RETH_HOME_MAINNET)/reth-data/logs" \
		"$(RETH_HOME_MAINNET)/reth-data/"reth.log*
	rm -rf "$(RETH_HOME_MAINNET)/node-data/data/"* \
		"$(RETH_HOME_MAINNET)/node-data/node-data" \
		"$(RETH_HOME_MAINNET)/node-data/node.log"
	mkdir -p "$(RETH_HOME_MAINNET)/node-data/data"
	@printf '{\n  "height": "0",\n  "round": 0,\n  "step": 0\n}\n' > "$(RETH_HOME_MAINNET)/node-data/data/priv_validator_state.json"
	@echo "Mainnet reth snapshot data cleaned."

clean-hoodi-reth:
	@echo "Cleaning hoodi reth snapshot data at $(RETH_HOME_HOODI) (keeping config and static-nodes.json)..."
	rm -rf "$(RETH_HOME_HOODI)/reth-data/db" \
		"$(RETH_HOME_HOODI)/reth-data/static_files" \
		"$(RETH_HOME_HOODI)/reth-data/rocksdb" \
		"$(RETH_HOME_HOODI)/reth-data/morph" \
		"$(RETH_HOME_HOODI)/reth-data/historical-proofs" \
		"$(RETH_HOME_HOODI)/reth-data/exex" \
		"$(RETH_HOME_HOODI)/reth-data/blobstore" \
		"$(RETH_HOME_HOODI)/reth-data/txpool-transactions-backup.rlp" \
		"$(RETH_HOME_HOODI)/reth-data/known-peers.json" \
		"$(RETH_HOME_HOODI)/reth-data/invalid_block_hooks" \
		"$(RETH_HOME_HOODI)/reth-data/reth.toml" \
		"$(RETH_HOME_HOODI)/reth-data/logs" \
		"$(RETH_HOME_HOODI)/reth-data/"reth.log*
	rm -rf "$(RETH_HOME_HOODI)/node-data/data/"* \
		"$(RETH_HOME_HOODI)/node-data/node-data" \
		"$(RETH_HOME_HOODI)/node-data/node.log"
	mkdir -p "$(RETH_HOME_HOODI)/node-data/data"
	@printf '{\n  "height": "0",\n  "round": 0,\n  "step": 0\n}\n' > "$(RETH_HOME_HOODI)/node-data/data/priv_validator_state.json"
	@echo "Hoodi reth snapshot data cleaned."

# Helper: download tarball with resume and verify SHA-256 checksum against $(2)/$(1).tar.gz.sha256.
# $(1) = snapshot name, $(2) = download URL base, $(3) = target directory
define fetch-and-verify-snapshot
	mkdir -p "$(3)"; \
	if [ ! -f "$(3)/$(1).tar.gz" ] || [ "$(SKIP_SHA256_CHECK)" != "1" ]; then \
		echo "Downloading $(1).tar.gz from $(2)..."; \
		wget -c -O "$(3)/$(1).tar.gz" "$(2)/$(1).tar.gz" || { echo "Error: download failed."; exit 1; }; \
	else \
		echo "Found existing $(3)/$(1).tar.gz, skipping download."; \
	fi; \
	if [ "$(SKIP_SHA256_CHECK)" != "1" ]; then \
		echo "Verifying SHA-256 checksum for $(1).tar.gz..."; \
		wget -q -O "$(3)/$(1).tar.gz.sha256" "$(2)/$(1).tar.gz.sha256" || { echo "Error: failed to download $(1).tar.gz.sha256 (set SKIP_SHA256_CHECK=1 to bypass)."; exit 1; }; \
		EXPECTED=$$(awk '{print $$1}' "$(3)/$(1).tar.gz.sha256"); \
		if command -v sha256sum >/dev/null 2>&1; then \
			ACTUAL=$$(sha256sum "$(3)/$(1).tar.gz" | awk '{print $$1}'); \
		elif command -v shasum >/dev/null 2>&1; then \
			ACTUAL=$$(shasum -a 256 "$(3)/$(1).tar.gz" | awk '{print $$1}'); \
		else \
			ACTUAL=$$(openssl dgst -sha256 "$(3)/$(1).tar.gz" | awk '{print $$NF}'); \
		fi; \
		rm -f "$(3)/$(1).tar.gz.sha256"; \
		if [ "$$EXPECTED" != "$$ACTUAL" ]; then \
			echo "Error: SHA-256 mismatch for $(3)/$(1).tar.gz (expected $$EXPECTED, got $$ACTUAL)."; \
			echo "Remove the corrupted tarball and retry."; \
			exit 1; \
		fi; \
		echo "SHA-256 verified ($$ACTUAL)."; \
	fi
endef

# Helper: extract tarball (uses pigz when available for faster multi-core decompression).
# $(1) = tarball path, $(2) = destination directory
define extract-tar-gz
	if command -v pigz >/dev/null 2>&1; then \
		pigz -dc "$(1)" | tar -xf - -C "$(2)" || { echo "Error: extraction failed."; exit 1; }; \
	else \
		tar -xzf "$(1)" -C "$(2)" || { echo "Error: extraction failed."; exit 1; }; \
	fi
endef

# Helper: download, extract, and move geth snapshot data into MORPH_HOME.
# Cleans existing Tendermint DB members before moving so switching snapshots or
# clients never fails halfway with "Directory not empty".
# $(1) = snapshot name, $(2) = download URL base, $(3) = MORPH_HOME, $(4) = network (mainnet|hoodi)
define setup-snapshot-data
	@if [ -d "$(3)/geth-data/geth/chaindata" ]; then \
		echo "Snapshot data already in place at $(3), skipping setup."; \
	else \
		echo "Setting up snapshot data for $(3)..."; \
		if [ ! -d "$(3)/$(1)" ]; then \
			$(call fetch-and-verify-snapshot,$(1),$(2),$(3)); \
			echo "Extracting $(1).tar.gz..."; \
			$(call extract-tar-gz,$(3)/$(1).tar.gz,$(3)); \
			rm -f "$(3)/$(1).tar.gz"; \
		else \
			echo "Found existing $(3)/$(1)/ directory, skipping download."; \
		fi; \
		[ -d "$(3)/$(1)/geth/chaindata" ] || { echo "Error: expected $(3)/$(1)/geth/chaindata — is $(1) a geth snapshot?"; exit 1; }; \
		[ -d "$(3)/$(1)/data" ] || { echo "Error: expected $(3)/$(1)/data in snapshot $(1)."; exit 1; }; \
		mkdir -p "$(3)/geth-data" "$(3)/node-data/data" "$(3)/node-data/config"; \
		[ -f "$(3)/node-data/config/config.toml" ] || cp "../$(4)/node-data/config/config.toml" "$(3)/node-data/config/config.toml"; \
		[ -f "$(3)/node-data/config/genesis.json" ] || cp "../$(4)/node-data/config/genesis.json" "$(3)/node-data/config/genesis.json"; \
		[ -f "$(3)/geth-data/static-nodes.json" ] || cp "../$(4)/geth-data/static-nodes.json" "$(3)/geth-data/static-nodes.json"; \
		echo "Moving geth data to $(3)/geth-data/..."; \
		rm -rf "$(3)/geth-data/geth"; \
		mv "$(3)/$(1)/geth" "$(3)/geth-data/" || { echo "Error: failed to move geth data."; exit 1; }; \
		echo "Replacing node data in $(3)/node-data/data/..."; \
		rm -rf "$(3)/node-data/data/"* "$(3)/node-data/node-data"; \
		for item in "$(3)/$(1)/data/"*; do \
			[ -e "$$item" ] || continue; \
			mv "$$item" "$(3)/node-data/data/" || { echo "Error: failed to move $$item."; exit 1; }; \
		done; \
		rm -rf "$(3)/$(1)"; \
		[ -f "$(3)/node-data/data/priv_validator_state.json" ] || printf '{\n  "height": "0",\n  "round": 0,\n  "step": 0\n}\n' > "$(3)/node-data/data/priv_validator_state.json"; \
		echo "Snapshot data ready at $(3)."; \
	fi
endef

# Helper: download, extract, and move a RETH snapshot into RETH_HOME. Reth snapshots
# pack a different layout than geth: <snapshot>/reth-data/{db,static_files,rocksdb,morph}
# plus <snapshot>/data/* for the node. Cleans existing node-data/data, node-data/node-data,
# and stale reth-data members before moving so migrating from geth or switching snapshots is safe.
# $(1) = snapshot name, $(2) = download URL base, $(3) = RETH_HOME, $(4) = network (mainnet|hoodi)
define setup-snapshot-data-reth
	@if [ -d "$(3)/reth-data/db" ]; then \
		echo "Reth snapshot data already in place at $(3), skipping setup."; \
	else \
		echo "Setting up reth snapshot data for $(3)..."; \
		if [ ! -d "$(3)/$(1)" ]; then \
			$(call fetch-and-verify-snapshot,$(1),$(2),$(3)); \
			echo "Extracting $(1).tar.gz..."; \
			$(call extract-tar-gz,$(3)/$(1).tar.gz,$(3)); \
			rm -f "$(3)/$(1).tar.gz"; \
		else \
			echo "Found existing $(3)/$(1)/ directory, skipping download."; \
		fi; \
		[ -d "$(3)/$(1)/reth-data/db" ] || { echo "Error: expected $(3)/$(1)/reth-data/db — is $(1) a reth snapshot?"; exit 1; }; \
		[ -d "$(3)/$(1)/data" ] || { echo "Error: expected $(3)/$(1)/data in snapshot $(1)."; exit 1; }; \
		mkdir -p "$(3)/reth-data/logs" "$(3)/node-data/data" "$(3)/node-data/config"; \
		[ -f "$(3)/node-data/config/config.toml" ] || cp "../$(4)/node-data/config/config.toml" "$(3)/node-data/config/config.toml"; \
		[ -f "$(3)/node-data/config/genesis.json" ] || cp "../$(4)/node-data/config/genesis.json" "$(3)/node-data/config/genesis.json"; \
		echo "Replacing reth data in $(3)/reth-data/..."; \
		rm -rf "$(3)/reth-data/historical-proofs" "$(3)/reth-data/reth.toml"; \
		for item in "$(3)/$(1)/reth-data/"*; do \
			[ -e "$$item" ] || continue; \
			base=$$(basename "$$item"); \
			rm -rf "$(3)/reth-data/$$base"; \
			mv "$$item" "$(3)/reth-data/" || { echo "Error: failed to move $$item."; exit 1; }; \
		done; \
		echo "Replacing node data in $(3)/node-data/data/..."; \
		rm -rf "$(3)/node-data/data/"* "$(3)/node-data/node-data"; \
		for item in "$(3)/$(1)/data/"*; do \
			[ -e "$$item" ] || continue; \
			mv "$$item" "$(3)/node-data/data/" || { echo "Error: failed to move $$item."; exit 1; }; \
		done; \
		rm -rf "$(3)/$(1)"; \
		[ -f "$(3)/reth-data/static-nodes.json" ] || cp "../$(4)/reth-data/static-nodes.json" "$(3)/reth-data/static-nodes.json" 2>/dev/null || echo "Warning: no static-nodes.json found in ../$(4)/reth-data/; --trusted-peers will be empty."; \
		[ -f "$(3)/node-data/data/priv_validator_state.json" ] || printf '{\n  "height": "0",\n  "round": 0,\n  "step": 0\n}\n' > "$(3)/node-data/data/priv_validator_state.json"; \
		echo "Reth snapshot data ready at $(3)."; \
	fi
endef

## quickstart targets (one-command setup and run)

quickstart-hoodi-node: generate-jwt-hoodi
	@echo "=== Quickstart: Hoodi Node (Docker) ==="
	$(call setup-snapshot-data,$(HOODI_SNAPSHOT_NAME),https://snapshot.morph.network/hoodi,$(MORPH_HOME_HOODI),hoodi)
	MORPH_UID=$$(id -u) MORPH_GID=$$(id -g) $(COMPOSE) --env-file .env_hoodi up

quickstart-hoodi-node-binary: generate-jwt-hoodi build
	@echo "=== Quickstart: Hoodi Node (Binary) ==="
	$(call setup-snapshot-data,$(HOODI_SNAPSHOT_NAME),https://snapshot.morph.network/hoodi,$(MORPH_HOME_HOODI),hoodi)
	sh ./run-binary.sh .env_hoodi

quickstart-mainnet-node: generate-jwt
	@echo "=== Quickstart: Mainnet Node (Docker) ==="
	$(call setup-snapshot-data,$(MAINNET_SNAPSHOT_NAME),https://snapshot.morph.network/mainnet,$(MORPH_HOME_MAINNET),mainnet)
	MORPH_UID=$$(id -u) MORPH_GID=$$(id -g) $(COMPOSE) --env-file .env up

quickstart-mainnet-node-binary: generate-jwt build
	@echo "=== Quickstart: Mainnet Node (Binary) ==="
	$(call setup-snapshot-data,$(MAINNET_SNAPSHOT_NAME),https://snapshot.morph.network/mainnet,$(MORPH_HOME_MAINNET),mainnet)
	sh ./run-binary.sh .env

## reth quickstart targets (use the reth snapshot + morph-reth execution client)
quickstart-hoodi-reth-node: generate-jwt-hoodi
	@echo "=== Quickstart: Hoodi Node with reth (Docker) ==="
	$(call setup-snapshot-data-reth,$(HOODI_RETH_SNAPSHOT_NAME),https://snapshot.morph.network/hoodi,$(RETH_HOME_HOODI),hoodi)
	RETH_UID=$$(id -u) RETH_GID=$$(id -g) $(COMPOSE) -f docker-compose.reth.yml --env-file .env_hoodi up

quickstart-hoodi-reth-node-binary: generate-jwt-hoodi build-reth-all
	@echo "=== Quickstart: Hoodi Node with reth (Binary) ==="
	$(call setup-snapshot-data-reth,$(HOODI_RETH_SNAPSHOT_NAME),https://snapshot.morph.network/hoodi,$(RETH_HOME_HOODI),hoodi)
	sh ./run-binary-reth.sh .env_hoodi

quickstart-mainnet-reth-node: generate-jwt
	@echo "=== Quickstart: Mainnet Node with reth (Docker) ==="
	$(call setup-snapshot-data-reth,$(MAINNET_RETH_SNAPSHOT_NAME),https://snapshot.morph.network/mainnet,$(RETH_HOME_MAINNET),mainnet)
	RETH_UID=$$(id -u) RETH_GID=$$(id -g) $(COMPOSE) -f docker-compose.reth.yml --env-file .env up

quickstart-mainnet-reth-node-binary: generate-jwt build-reth-all
	@echo "=== Quickstart: Mainnet Node with reth (Binary) ==="
	$(call setup-snapshot-data-reth,$(MAINNET_RETH_SNAPSHOT_NAME),https://snapshot.morph.network/mainnet,$(RETH_HOME_MAINNET),mainnet)
	sh ./run-binary-reth.sh .env


# Common function for download, SHA-256 verification, and decompression
# $(1) = snapshot name, $(2) = download URL base, $(3) = target directory
define download-and-decompress
	@echo "Checking for required tools (wget, tar)..."; \
	if ! command -v wget > /dev/null; then \
		echo "Error: wget is not installed."; \
		exit 1; \
	fi; \
	if ! command -v tar > /dev/null; then \
		echo "Error: tar is not installed."; \
		exit 1; \
	fi; \
	echo "Tools are available."; \
	$(call fetch-and-verify-snapshot,$(1),$(2),$(3)); \
	echo "Decompressing $(1).tar.gz..."; \
	$(call extract-tar-gz,$(3)/$(1).tar.gz,$(3)); \
	echo "$(1).tar.gz decompressed successfully."; \
	rm -f "$(3)/$(1).tar.gz";
endef

# Targets

download-and-decompress-mainnet-snapshot:
	$(call download-and-decompress,$(MAINNET_SNAPSHOT_NAME),https://snapshot.morph.network/mainnet,$(MORPH_HOME_MAINNET))

download-and-decompress-hoodi-snapshot:
	$(call download-and-decompress,$(HOODI_SNAPSHOT_NAME),https://snapshot.morph.network/hoodi,$(MORPH_HOME_HOODI))

## reth snapshots (separate from the geth snapshots above)
download-and-decompress-mainnet-reth-snapshot:
	$(call download-and-decompress,$(MAINNET_RETH_SNAPSHOT_NAME),https://snapshot.morph.network/mainnet,$(RETH_HOME_MAINNET))

download-and-decompress-hoodi-reth-snapshot:
	$(call download-and-decompress,$(HOODI_RETH_SNAPSHOT_NAME),https://snapshot.morph.network/hoodi,$(RETH_HOME_HOODI))

# Backward-compatible aliases used in older PR/test plans
download-and-decompress-mainnet-mpt-snapshot: download-and-decompress-mainnet-snapshot

download-and-decompress-hoodi-mpt-snapshot: download-and-decompress-hoodi-snapshot
