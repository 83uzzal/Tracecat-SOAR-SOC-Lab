#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_NAME="Tracecat SOAR SOC Lab"
MIN_RAM_GB=8
MIN_DISK_GB=30

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info() { echo -e "${GREEN}[INFO]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }

echo
echo "======================================"
echo "  ${PROJECT_NAME} - System Preflight"
echo "======================================"
echo

# Operating system
if [[ ! -r /etc/os-release ]]; then
    error "Cannot identify operating system."
    exit 1
fi

source /etc/os-release

if [[ "${ID:-}" != "ubuntu" ]]; then
    error "Ubuntu is required. Detected: ${PRETTY_NAME:-unknown}"
    exit 1
fi

VERSION_ID="${VERSION_ID:-0}"

if ! python3 -c 'import sys; sys.exit(0 if tuple(map(int,sys.argv[1].split("."))) >= (22,4) else 1)' "$VERSION_ID" 2>/dev/null; then
    error "Ubuntu 22.04 or newer is required."
    exit 1
fi

info "Operating system: ${PRETTY_NAME}"

# Required commands
MISSING=()

for cmd in git curl python3 awk grep sed ip ss; do
    command -v "$cmd" >/dev/null 2>&1 || MISSING+=("$cmd")
done

if ((${#MISSING[@]})); then
    error "Missing commands: ${MISSING[*]}"
    error "Install these dependencies, then run setup again."
    exit 1
fi

info "Required system commands are available."

# Docker
if ! command -v docker >/dev/null 2>&1; then
    error "Docker Engine is not installed."
    exit 1
fi

DOCKER=(docker)

if ! docker info >/dev/null 2>&1; then
    if ! command -v sudo >/dev/null 2>&1; then
        error "Docker requires sudo, but sudo is unavailable."
        exit 1
    fi

    if ! sudo -v; then
        error "Sudo authentication failed."
        exit 1
    fi

    DOCKER=(sudo docker)

    if ! "${DOCKER[@]}" info >/dev/null 2>&1; then
        error "Docker daemon is unavailable, even with sudo."
        exit 1
    fi

    warn "Docker requires sudo. The installer will use sudo for Docker commands."
fi

info "Docker Engine: $("${DOCKER[@]}" --version)"

if ! "${DOCKER[@]}" compose version >/dev/null 2>&1; then
    error "Docker Compose plugin is unavailable."
    exit 1
fi

COMPOSE_VERSION=$("${DOCKER[@]}" compose version --short)

if ! python3 -c 'import re,sys; m=re.match(r"v?(\d+)\.(\d+)\.(\d+)", sys.argv[1]); sys.exit(0 if m and tuple(map(int,m.groups())) >= (2,24,4) else 1)' "$COMPOSE_VERSION"; then
    error "Docker Compose v2.24.4 or newer is required. Found: ${COMPOSE_VERSION}"
    exit 1
fi

info "Docker Compose: ${COMPOSE_VERSION}"

# Memory
MEM_KB=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
MEM_GB=$(( MEM_KB / 1024 / 1024 ))

info "Available physical memory: ${MEM_GB} GiB"

if (( MEM_GB < MIN_RAM_GB )); then
    warn "Recommended minimum RAM is ${MIN_RAM_GB} GiB."
fi

# Disk
DISK_GB=$(df -BG --output=avail . | tail -1 | tr -dc '0-9')

info "Available disk space: ${DISK_GB} GiB"

if (( DISK_GB < MIN_DISK_GB )); then
    warn "Recommended minimum free disk space is ${MIN_DISK_GB} GiB."
fi

# Network information
LAN_IP=$(ip -4 route get 1.1.1.1 2>/dev/null \
    | awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}' || true)

if [[ -n "$LAN_IP" ]]; then
    info "Detected network IP: ${LAN_IP}"
else
    warn "Could not automatically detect a LAN IP."
fi

echo
info "Preflight checks completed."

# Deployment mode
echo
echo "Select deployment mode:"
echo "  1) Lite (recommended)"
echo "  2) Full"
read -r -p "Choose [1]: " MODE_CHOICE
MODE_CHOICE="${MODE_CHOICE:-1}"

case "$MODE_CHOICE" in
    1) DEPLOYMENT_MODE="lite"; COMPOSE_TEMPLATE="docker-compose.security.yml" ;;
    2) DEPLOYMENT_MODE="full"; COMPOSE_TEMPLATE="docker-compose.security.full.yml" ;;
    *) error "Invalid deployment mode."; exit 1 ;;
esac

# Keep this installation separate from the existing validation clone.
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
INSTALL_DIR="$DATA_HOME/tracecat-soar-soc-lab/installation"
UPSTREAM_DIR="$INSTALL_DIR/upstream"
REGISTRY_DIR="$INSTALL_DIR/local-registry"
UPSTREAM_URL="https://github.com/TracecatHQ/tracecat.git"
UPSTREAM_COMMIT="111074b5f753e03b3c4b097544e3605340e6330f"
CLUSTER_NUM=99
PUBLIC_PORT=$((80 + (CLUSTER_NUM - 1) * 100))

INSTALL_DIR_CREATED_BY_THIS_RUN=0

cleanup_on_error() {
    local exit_code="$1"

    # Prevent recursive cleanup if another error or signal occurs.
    trap - ERR INT TERM

    if (( INSTALL_DIR_CREATED_BY_THIS_RUN == 1 )); then
        warn "Installation preparation failed. Removing only this run's incomplete installation."
        rm -rf -- "$INSTALL_DIR" || true
    fi

    exit "$exit_code"
}

trap 'cleanup_on_error "$?"' ERR
trap 'cleanup_on_error 130' INT
trap 'cleanup_on_error 143' TERM

if [[ -e "$INSTALL_DIR" ]]; then
    error "Installation directory already exists: $INSTALL_DIR"
    error "Nothing was overwritten. Inspect or choose another installation path."
    exit 1
fi

if [[ -z "$LAN_IP" ]]; then
    error "Could not detect LAN IP. Configure network and retry."
    exit 1
fi

# Refuse to use a cluster if any of its host ports are occupied.
PORTS=(
    "$PUBLIC_PORT" 12800 15232 16179 17033
    17800 17881 18800 18801
    19240 19241 19242 19264 19265 19292
)
for port in "${PORTS[@]}"; do
    if ss -H -lnt "( sport = :$port )" | grep -q .; then
        error "Required host port $port is already in use."
        error "No existing service will be stopped or changed."
        exit 1
    fi
done

info "Mode: $DEPLOYMENT_MODE"
info "Install directory: $INSTALL_DIR"
info "LAN address: $LAN_IP"
info "Public URL: http://$LAN_IP:$PUBLIC_PORT"
info "Pinned Tracecat commit: $UPSTREAM_COMMIT"

echo
warn "This installer will clone Tracecat and create a private .env file."
warn "This installer does not start containers."
read -r -p "Continue with installation preparation? [y/N]: " CONFIRM
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    info "Cancelled. No installation files were created."
    exit 0
fi

mkdir -p "$(dirname "$INSTALL_DIR")"
mkdir "$INSTALL_DIR"
INSTALL_DIR_CREATED_BY_THIS_RUN=1
mkdir "$REGISTRY_DIR"

info "Cloning the pinned Tracecat source..."
git clone --no-checkout "$UPSTREAM_URL" "$UPSTREAM_DIR"
git -C "$UPSTREAM_DIR" checkout --detach "$UPSTREAM_COMMIT"

ACTUAL_COMMIT=$(git -C "$UPSTREAM_DIR" rev-parse HEAD)
if [[ "$ACTUAL_COMMIT" != "$UPSTREAM_COMMIT" ]]; then
    error "Tracecat commit verification failed."
    false
fi

cp "$UPSTREAM_DIR/.env.example" "$UPSTREAM_DIR/.env"
cp "templates/$COMPOSE_TEMPLATE" "$UPSTREAM_DIR/docker-compose.security.yml"
chmod 600 "$UPSTREAM_DIR/.env"

# Generate independent secrets and replace only selected .env keys.
python3 - "$UPSTREAM_DIR/.env" "$REGISTRY_DIR" "$LAN_IP" "$PUBLIC_PORT" <<'PYENV'
import base64
import os
import secrets
import string
import sys
from pathlib import Path

env_path = Path(sys.argv[1])
registry = sys.argv[2]
lan_ip = sys.argv[3]
port = sys.argv[4]

alphabet = string.ascii_letters + string.digits
def password():
    return ''.join(secrets.choice(alphabet) for _ in range(40))

values = {
    "TRACECAT__DB_ENCRYPTION_KEY": base64.urlsafe_b64encode(os.urandom(32)).decode(),
    "TRACECAT__SERVICE_KEY": secrets.token_hex(32),
    "TRACECAT__SIGNING_SECRET": secrets.token_hex(32),
    "USER_AUTH_SECRET": secrets.token_hex(32),
    "TRACECAT__POSTGRES_PASSWORD": password(),
    "TEMPORAL__POSTGRES_PASSWORD": password(),
    "MINIO_ROOT_PASSWORD": password(),
    "TRACECAT__LOCAL_REPOSITORY_ENABLED": "false",
    "TRACECAT__LOCAL_REPOSITORY_PATH": registry,
    "TRACECAT__ALLOW_ORIGINS": f"http://localhost:3000,http://{lan_ip}:{port}",
    "PUBLIC_APP_PORT": port,
    "TRACECAT_BIND_IP": lan_ip,
    "TRACECAT__USE_PORTLESS": "0",
    "PUBLIC_APP_URL": f"http://{lan_ip}:{port}",
    "PUBLIC_API_URL": f"http://{lan_ip}:{port}/api",
    "CLUSTER_PUBLIC_APP_URL_OVERRIDE": f"http://{lan_ip}:{port}",
    "CLUSTER_PUBLIC_API_URL_OVERRIDE": f"http://{lan_ip}:{port}/api",
    "TRACECAT__PUBLIC_APP_URL": f"http://{lan_ip}:{port}",
    "TRACECAT__PUBLIC_API_URL": f"http://{lan_ip}:{port}/api",
    "NEXT_PUBLIC_APP_URL": f"http://{lan_ip}:{port}",
    "NEXT_PUBLIC_API_URL": f"http://{lan_ip}:{port}/api",
    "TRACECAT__AUTH_TYPES": "basic",
}
lines = env_path.read_text().splitlines()
seen = set()
out = []
for line in lines:
    key = line.split("=", 1)[0] if "=" in line else ""
    if key in values:
        out.append(f"{key}={values[key]}")
        seen.add(key)
    else:
        out.append(line)
missing = set(values) - seen
for key in sorted(missing):
    out.append(f"{key}={values[key]}")
env_path.write_text("\n".join(out) + "\n")
env_path.chmod(0o600)
PYENV

info "Tracecat source pinned and verified."
info "Private environment file generated."
info "Compose security override installed."

echo
echo "Preparation completed successfully."
echo "Install directory: $INSTALL_DIR"
echo "Mode: $DEPLOYMENT_MODE"
echo "Public URL: http://$LAN_IP:$PUBLIC_PORT"
echo
warn "No containers have been started."
warn "Review system resources before approving deployment."
