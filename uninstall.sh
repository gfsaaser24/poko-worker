#!/usr/bin/env bash
# Removes Poko's runner from this server: its container, any video still running, and (if you
# say so) its image and settings. Nothing else on the machine is touched.
set -euo pipefail

DIR="${POKO_DIR:-$HOME/poko-worker}"
DOCKER="docker"
docker info >/dev/null 2>&1 || DOCKER="sudo docker"

if [[ -f "$DIR/docker-compose.yml" ]]; then
  (cd "$DIR" && $DOCKER compose down)
fi
runs="$($DOCKER ps -aq --filter label=poko.managed=1)"
if [[ -n "$runs" ]]; then
  echo "Stopping the videos still running…"
  # shellcheck disable=SC2086
  $DOCKER rm -f $runs >/dev/null
fi

# Without a terminal to ask in (or POKO_REMOVE_ALL=1), the image and settings are kept (or removed).
ask_yes() {
  local answer=""
  if [[ "${POKO_REMOVE_ALL:-}" == "1" ]]; then return 0; fi
  { : </dev/tty; } 2>/dev/null || return 1
  read -rp "$1 [y/N] " answer </dev/tty || return 1
  [[ "$answer" =~ ^[Yy] ]]
}

if ask_yes "Also delete Poko's worker image (about 3 GB)?"; then
  $DOCKER image ls --format '{{.Repository}}:{{.Tag}}' | grep '/poko-worker:' | xargs -r $DOCKER image rm >/dev/null || true
fi
if ask_yes "Delete $DIR with its settings and key?"; then
  rm -rf "$DIR"
fi
echo "Poko's runner is removed. Remove the machine in Poko → Settings → Machines too."
