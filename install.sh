#!/usr/bin/env bash
# Installs Poko's runner on this Linux server, so your Poko cloud videos are made here.
#
#   curl -fsSL https://raw.githubusercontent.com/kushalpoddar/poko-worker/main/install.sh -o install.sh && bash install.sh
#
# It asks for the machine's key (Poko → Settings → Machines → Add machine) and a port.
# To run it without questions, set POKO_MACHINE_KEY (and POKO_PORT, POKO_MAX_RUNS) first.
# Safe to run again: it keeps your settings and updates the runner.

set -euo pipefail

REPO_RAW="${POKO_REPO_RAW:-https://raw.githubusercontent.com/kushalpoddar/poko-worker/main}"
DIR="${POKO_DIR:-$HOME/poko-worker}"

info() { printf '→ %s\n' "$*"; }
ok() { printf '✓ %s\n' "$*"; }
warn() { printf '! %s\n' "$*"; }
die() { printf '✗ %s\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == "Linux" ]] || die "Run this on the Linux server, not on your own computer."
case "$(uname -m)" in
  x86_64|amd64) ;;
  *) die "Poko's worker needs an x86 (amd64) server; this one is $(uname -m)." ;;
esac

SUDO=""
if [[ "$(id -u)" -ne 0 ]]; then
  command -v sudo >/dev/null 2>&1 || die "Run this as root, or install sudo."
  SUDO="sudo"
fi

# A terminal to ask in: stdin, or /dev/tty when the script itself came in on stdin.
have_tty() { [[ -t 0 ]] || { : </dev/tty; } 2>/dev/null; }

ask() {
  # ask VAR "Question" default [secret]: keeps VAR when it's set; with no terminal, takes the default.
  local var="$1" question="$2" default="${3:-}" secret="${4:-}" answer
  if [[ -n "${!var:-}" ]]; then return; fi
  if ! have_tty; then
    [[ -n "$default" ]] || die "There's no terminal to ask for $var here. Set it first, for example: $var=… bash install.sh"
    printf -v "$var" '%s' "$default"
    info "$var=$default (the default)"
    return
  fi
  if [[ -n "$secret" ]]; then
    read -rsp "$question: " answer </dev/tty; echo
  else
    read -rp "$question${default:+ [$default]}: " answer </dev/tty
  fi
  printf -v "$var" '%s' "${answer:-$default}"
}

# Docker: left as it is when it's already here.
if ! command -v docker >/dev/null 2>&1; then
  info "Installing Docker (get.docker.com)…"
  curl -fsSL https://get.docker.com | $SUDO sh
fi
DOCKER="docker"
if ! docker info >/dev/null 2>&1; then
  $SUDO docker info >/dev/null 2>&1 || die "Docker is installed but not running. Start it (sudo systemctl start docker) and run this again."
  DOCKER="$SUDO docker"
fi
$DOCKER compose version >/dev/null 2>&1 || die "Docker Compose v2 is missing. Install the docker-compose-plugin package and run this again."
ok "Docker $($DOCKER version --format '{{.Server.Version}}' 2>/dev/null || echo ready)"

mkdir -p "$DIR"
cd "$DIR"

# Settings from an earlier install stay unless you give new ones.
if [[ -f .env ]]; then
  # shellcheck disable=SC1091
  set -a; . ./.env; set +a
  info "Updating the runner in $DIR (settings kept)"
fi

ask POKO_MACHINE_KEY "Machine key from Poko (Settings → Machines)" "" secret
[[ "$POKO_MACHINE_KEY" == poko_machine.* ]] || die "That isn't a Poko machine key. Copy it from Poko → Settings → Machines (New key makes another)."

port_taken() { (ss -ltnH 2>/dev/null || netstat -ltn 2>/dev/null) | awk '{print $4}' | grep -Eq "[:.]$1\$"; }
runner_running() { $DOCKER ps --format '{{.Names}}' | grep -qx poko-runner; }
valid_port() { [[ "$1" =~ ^[0-9]+$ && "$1" -ge 1 && "$1" -le 65535 ]]; }

if [[ -n "${POKO_PORT:-}" ]]; then
  valid_port "$POKO_PORT" || die "The port must be a number from 1 to 65535."
  if port_taken "$POKO_PORT" && ! runner_running; then
    die "Port $POKO_PORT is already used by something else on this machine. Run again with another port (POKO_PORT=8788 bash install.sh), and use that port in Poko's address."
  fi
else
  # Suggest the first free port from 8787 up; ask again while the answer is taken.
  SUGGESTED_PORT=8787
  while port_taken "$SUGGESTED_PORT" && (( SUGGESTED_PORT < 8899 )); do SUGGESTED_PORT=$(( SUGGESTED_PORT + 1 )); done
  while :; do
    ask POKO_PORT "Port Poko rings this machine on" "$SUGGESTED_PORT"
    if ! valid_port "$POKO_PORT"; then
      warn "The port must be a number from 1 to 65535."
    elif port_taken "$POKO_PORT"; then
      warn "Port $POKO_PORT is already used by something else here."
    else
      break
    fi
    have_tty || die "Set POKO_PORT to a free port and run this again."
    POKO_PORT=""
  done
fi
[[ "$POKO_PORT" == 8787 ]] || info "Use port $POKO_PORT in this machine's address in Poko (for example 1.2.3.4:$POKO_PORT)."

CPUS="$(nproc)"
MEM_GB="$(awk '/MemTotal/ {printf "%.0f", $2/1024/1024}' /proc/meminfo)"
SUGGESTED=$(( CPUS / 4 < MEM_GB / 8 ? CPUS / 4 : MEM_GB / 8 ))
(( SUGGESTED < 1 )) && SUGGESTED=1
if (( CPUS < 4 || MEM_GB < 8 )); then
  warn "This machine has ${CPUS} CPUs and ${MEM_GB} GB. A video needs about 4 CPUs and 8 GB; it will run, but slowly."
fi
ask POKO_MAX_RUNS "Videos to make at once (${CPUS} CPUs, ${MEM_GB} GB here)" "$SUGGESTED"
[[ "$POKO_MAX_RUNS" =~ ^[0-9]+$ && "$POKO_MAX_RUNS" -ge 1 && "$POKO_MAX_RUNS" -le 16 ]] || die "Videos at once must be from 1 to 16."

DOCKER_GID="$(stat -c %g /var/run/docker.sock)"

umask 077
cat > .env <<ENV
# Poko's runner (github.com/kushalpoddar/poko-worker). After a change: docker compose up -d
POKO_MACHINE_KEY=${POKO_MACHINE_KEY}
POKO_PORT=${POKO_PORT}
POKO_BIND=${POKO_BIND:-0.0.0.0}
POKO_MAX_RUNS=${POKO_MAX_RUNS}
# Each video's limits.
POKO_RUN_CPUS=${POKO_RUN_CPUS:-4}
POKO_RUN_MEMORY=${POKO_RUN_MEMORY:-8g}
DOCKER_GID=${DOCKER_GID}
POKO_API_BASE=${POKO_API_BASE:-https://api.poko.video}
${POKO_WORKER_IMAGE:+POKO_WORKER_IMAGE=${POKO_WORKER_IMAGE}}
ENV
umask 022

fetch() {
  local name="$1" here
  here="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)"
  if [[ -n "$here" && -f "$here/$name" && "$here" != "$DIR" ]]; then
    cp "$here/$name" "$name"
  else
    curl -fsSL "$REPO_RAW/$name" -o "$name"
  fi
}
fetch docker-compose.yml
fetch uninstall.sh
chmod +x uninstall.sh

info "Downloading Poko's worker and starting the runner…"
$DOCKER compose up -d

for _ in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:${POKO_PORT}/poko/status" >/dev/null 2>&1; then
    ok "The runner is up on port ${POKO_PORT}."
    echo
    echo "  It shows as Online in Poko → Settings → Machines within a minute."
    if [[ "${POKO_BIND:-0.0.0.0}" == "127.0.0.1" ]]; then
      echo "  It listens on 127.0.0.1:${POKO_PORT} only: point your domain's proxy (nginx, Caddy) at it,"
      echo "  and use that domain as the address in Poko."
    else
      echo "  Poko rings this machine at the address you typed there. If you use a firewall, allow"
      echo "  TCP port ${POKO_PORT} (for example: sudo ufw allow ${POKO_PORT}/tcp). Videos still start"
      echo "  without it, up to 20 seconds later."
    fi
    echo
    echo "  Logs:      cd $DIR && $DOCKER compose logs -f"
    echo "  Settings:  $DIR/.env, then: $DOCKER compose up -d"
    echo "  Remove:    $DIR/uninstall.sh"
    exit 0
  fi
  sleep 2
done
die "The runner didn't start. See: cd $DIR && $DOCKER compose logs"
