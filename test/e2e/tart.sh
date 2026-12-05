#!/usr/bin/env bash
#
# Runs the whole bootstrap, from init.sh, in a new macOS virtual machine with Tart (https://tart.run), then verifies the
# result. The virtual machine bootstraps a snapshot of this working tree, uncommitted changes included. Logs go to
# test/e2e/.artifacts/<time>/. Needs a Mac with Apple Silicon.
#
# Usage: test/e2e/tart.sh [--keep] [--image <image>] [--profile <env file>]...
#
#   --keep               Keep the virtual machine after the run, to debug it (`tart run <name>` opens it again).
#   --image <image>      The Tart image to start from. Default: $MACOSBS_TART_IMAGE or the newest vanilla macOS image.
#   --profile <file>     An env file that answers the bootstrap's prompts. Repeat it to add files; later files win.
#                        Default: test/e2e/profile.env.

set -eo pipefail

REPO_PATH="$(
  cd "$(dirname "${BASH_SOURCE[0]}")/../.."
  pwd -P
)"

# The vanilla images have nothing installed but macOS itself, like a new Mac. Pick the newest macOS that has one:
# https://github.com/cirruslabs/macos-image-templates
IMAGE="${MACOSBS_TART_IMAGE:-ghcr.io/cirruslabs/macos-golden-gate-vanilla:latest}"
VM_NAME="macosbs-e2e-$(date +%Y%m%d-%H%M%S)"
VM_CPU="${MACOSBS_TART_CPU:-4}"
VM_MEMORY_MB="${MACOSBS_TART_MEMORY_MB:-8192}"
VM_DISK_GB="${MACOSBS_TART_DISK_GB:-100}"
# The vanilla images have this user, with this password, and SSH turned on.
VM_USER="admin"
VM_PASSWORD="admin"

KEEP_VM="false"
PROFILES=()
WORK_PATH=""
VM_PID=""

function log() {
  echo "[tart.sh $(date +%H:%M:%S)] $*"
}

function parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --keep) KEEP_VM="true" ;;
      --image) IMAGE="$2"; shift ;;
      --profile) PROFILES+=("$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")"); shift ;;
      *)
        echo >&2 "Unknown argument: $1"
        sed -n '2,13p' "${BASH_SOURCE[0]}" >&2
        return 1
        ;;
    esac
    shift
  done

  if [ "${#PROFILES[@]}" -eq 0 ]; then
    PROFILES=("$REPO_PATH/test/e2e/profile.env")
  fi
}

# Installs Tart when it is missing. Tart is in the third-party tap openai/tools, which Homebrew 7 only loads for
# trusted packages, so this trusts tart and its dependency softnet (not the whole tap).
function ensure_tart() {
  if hash tart 2>/dev/null; then
    return
  fi

  if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
    echo >&2 "Tart needs a Mac with Apple Silicon."
    return 1
  fi

  log "Installing Tart from the openai/tools Homebrew tap..."
  brew tap openai/tools
  brew trust --formula openai/tools/tart openai/tools/softnet
  HOMEBREW_NO_ASK=1 brew install --formula openai/tools/tart
}

function cleanup() {
  local -r exit_code=$?
  if [ -n "$VM_NAME" ] && grep -qx "$VM_NAME" <<< "$(tart list --quiet 2>/dev/null)"; then
    if [ "$KEEP_VM" == "true" ]; then
      log "Keeping the virtual machine $VM_NAME. Open it with: tart run $VM_NAME. Delete it with: tart delete $VM_NAME"
      if [ -n "$VM_PID" ]; then
        tart stop "$VM_NAME" >/dev/null 2>&1 || true
      fi
    else
      log "Deleting the virtual machine $VM_NAME..."
      tart stop "$VM_NAME" >/dev/null 2>&1 || true
      tart delete "$VM_NAME" || true
    fi
  fi
  if [ -n "$WORK_PATH" ]; then
    rm -rf "$WORK_PATH"
  fi
  exit "$exit_code"
}

# Copies the working tree, uncommitted changes included, to a new git repository, which init.sh clones in the
# virtual machine.
function snapshot_working_tree() {
  local -r snapshot_path="$WORK_PATH/source"
  mkdir -p "$snapshot_path"
  rsync -a --exclude .git --exclude test/.cache --exclude test/e2e/.artifacts "$REPO_PATH/" "$snapshot_path/"
  git -C "$snapshot_path" init --quiet --initial-branch main
  git -C "$snapshot_path" add --all
  git -C "$snapshot_path" -c user.name="macos-bootstrap e2e" -c user.email="e2e@localhost" \
    -c commit.gpgsign=false commit --quiet --message "Snapshot of the working tree for an end-to-end run"
}

# Runs a command in the virtual machine over SSH. SSH asks for the password through SSH_ASKPASS, so no key and no
# extra tool (like sshpass) is needed.
function vm_ssh() {
  SSH_ASKPASS="$WORK_PATH/askpass.sh" SSH_ASKPASS_REQUIRE=force DISPLAY=none \
    ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
      -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive \
      -o NumberOfPasswordPrompts=1 -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=10 \
      "$VM_USER@$VM_IP" "$@" < /dev/null
}

function start_vm() {
  log "Cloning $IMAGE to $VM_NAME (the first run downloads the image)..."
  tart clone "$IMAGE" "$VM_NAME"
  tart set "$VM_NAME" --cpu "$VM_CPU" --memory "$VM_MEMORY_MB" --disk-size "$VM_DISK_GB"

  log "Starting $VM_NAME without a display..."
  tart run "$VM_NAME" --no-graphics \
    --dir="source:$WORK_PATH/source:ro" \
    --dir="artifacts:$ARTIFACTS_PATH" \
    > "$ARTIFACTS_PATH/tart-run.log" 2>&1 &
  VM_PID=$!

  VM_IP=$(tart ip "$VM_NAME" --wait 300)
  log "The virtual machine has the IP address $VM_IP. Waiting for SSH..."

  printf '#!/bin/sh\necho %s\n' "$VM_PASSWORD" > "$WORK_PATH/askpass.sh"
  chmod 700 "$WORK_PATH/askpass.sh"

  local attempt
  for attempt in $(seq 1 60); do
    if vm_ssh true 2>/dev/null; then
      log "SSH is ready."
      return
    fi
    sleep 5
  done
  echo >&2 "SSH did not answer after $attempt attempts."
  return 1
}

# Lets the user run sudo without a password, as on a CI runner, so that nothing waits for one. It is the only change
# the test makes to the virtual machine before the bootstrap.
function prepare_vm() {
  log "Allowing sudo without a password for $VM_USER..."
  vm_ssh "sudo -n true 2>/dev/null || echo '$VM_PASSWORD' | sudo -S -p '' sh -c \
    'echo \"$VM_USER ALL=(ALL) NOPASSWD: ALL\" > /etc/sudoers.d/macosbs-e2e && chmod 440 /etc/sudoers.d/macosbs-e2e'"
  vm_ssh "sw_vers; uname -m"
}

function run_bootstrap() {
  local -r share="/Volumes/My Shared Files"
  local profile_arguments="" profile
  for profile in "${PROFILES[@]}"; do
    cp "$profile" "$ARTIFACTS_PATH/input-$(basename "$profile")"
    profile_arguments="$profile_arguments '$share/artifacts/input-$(basename "$profile")'"
  done

  log "Running init.sh in the virtual machine. The output also goes to $ARTIFACTS_PATH/."
  vm_ssh "bash '$share/source/test/e2e/run.sh' --yes-this-machine \
    --repository '$share/source' --ref main --artifacts '$share/artifacts' $profile_arguments"
}

function main() {
  parse_arguments "$@"
  ensure_tart

  ARTIFACTS_PATH="$REPO_PATH/test/e2e/.artifacts/$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$ARTIFACTS_PATH"
  WORK_PATH="$(mktemp -d)"
  trap cleanup EXIT

  snapshot_working_tree
  start_vm
  prepare_vm

  local result=0
  run_bootstrap || result=$?

  if [ "$result" -eq 0 ]; then
    log "PASSED. Logs: $ARTIFACTS_PATH"
  else
    log "FAILED (exit code $result). Logs: $ARTIFACTS_PATH"
  fi
  return "$result"
}

main "$@"
