#!/usr/bin/env bash
# Runs one of the Satin engine's own checks against this fork checkout, as
# `.github/workflows/fork.yml` does. The engine is megaeth-labs/mega-evm, whose `next/` workspace
# finds the fork at `../../evm2`; this script only checks that layout and the lockfile, then calls
# the engine's script, so the check is the engine's own.
#
# Usage: engine.sh <ci-local|mega-eest>
#   ci-local   next/diff/scripts/ci-local.sh (fmt, clippy, tests, the sample gates, their negative
#              controls and the fault injections)
#   mega-eest  next/scripts/mega-eest-gate.sh (the Mega EEST slice and its negative control)
#   ENGINE_DIR is the engine checkout, by default `mega-evm` next to this repository's checkout.
#   ENGINE_REF, when set, names the engine revision in messages.
#
# The engine builds with `--locked`. When `next/Cargo.lock` does not match this fork's crates (a
# sync that moves their versions or dependencies), the engine checks cannot run against this
# checkout until the engine relocks, so this fails first and says so, instead of relocking here:
# a relocked run would check a lockfile and a Mega EEST adapter that no engine commit holds.
# Run the workflow by hand with `engine-ref` set to the engine branch that relocks.
set -euo pipefail

check=${1:?usage: engine.sh <ci-local|mega-eest>}
fork=$(cd "$(dirname "$0")/../.." && pwd -P)
engine=$(cd "${ENGINE_DIR:-$fork/../mega-evm}" && pwd -P)
next=$engine/next
ref=${ENGINE_REF:-$(git -C "$engine" rev-parse --short HEAD)}

error() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::error title=$1::$2"
  fi
  echo "engine.sh: $2" >&2
  exit 1
}

if [ ! -f "$next/Cargo.toml" ]; then
  error "No engine" "$engine has no next/ workspace."
fi
if [ "$(cd "$next/../../evm2" 2> /dev/null && pwd -P)" != "$fork" ]; then
  error "Layout" "the engine's next/ finds the fork at ../../evm2, which is not this checkout ($fork)."
fi
echo "engine $(git -C "$engine" rev-parse HEAD) ($ref), fork $(git -C "$fork" rev-parse HEAD)"

# The engine's lockfile against this fork's crates.
fork_version=$(sed -n '/^\[workspace\.package\]/,/^\[/s/^version = "\(.*\)"$/\1/p' "$fork/Cargo.toml")
lock_version=$(awk '$0 == "name = \"evm2\"" { getline; gsub(/^version = "|"$/, ""); print; exit }' "$next/Cargo.lock")
if ! out=$(cd "$next" && cargo metadata --locked --format-version 1 2>&1 > /dev/null); then
  if grep -q -- '--locked' <<< "$out"; then
    printf '%s\n' "$out" >&2
    error "Engine lockfile" "next/Cargo.lock of the engine at $ref does not match this fork's crates (evm2 $fork_version here, $lock_version in the lock). The engine checks build with --locked, so they need an engine change that relocks first: run this workflow by hand with engine-ref set to the engine branch that relocks the fork."
  fi
  printf '%s\n' "$out" >&2
  error "cargo metadata" "cargo metadata failed in the engine's next/."
fi
echo "next/Cargo.lock matches this fork's crates (evm2 $fork_version)."

cd "$engine"
case "$check" in
  ci-local)
    bash next/diff/scripts/ci-local.sh
    ;;
  mega-eest)
    log=$(mktemp)
    status=0
    bash next/scripts/mega-eest-gate.sh 2>&1 | tee "$log" || status=$?
    if [ "$status" != 0 ] && grep -q 'because --locked was passed' "$log"; then
      error "Mega EEST adapter lockfile" "the Mega EEST suite at the engine's MEGA_EEST_REV (next/mega-eest.env) locks other versions of this fork's crates; the engine needs a suite revision whose adapter lockfile matches."
    fi
    exit "$status"
    ;;
  *)
    echo "usage: engine.sh <ci-local|mega-eest>" >&2
    exit 2
    ;;
esac
