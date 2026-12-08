#!/usr/bin/env bash
# The fork's own checks, as `.github/workflows/fork.yml` runs them.
#
# Usage: checks.sh <lint|test>
#   lint  fmt, clippy on every crate, feature and target with warnings denied, and the docs.
#   test  nextest on every crate with every feature, the JIT included.
#   Run from anywhere; the commands run at the repository root. FORK_TOOLCHAIN names the toolchain
#   (the workflow sets it). Both need LLVM for the JIT crates (`install-llvm.sh` on a runner).
#
# The docs deny warnings except `rustdoc::redundant_explicit_links`: two links in upstream's
# sources (`evm/tx.rs`, `evm/state/mod.rs`) set an explicit target their label already resolves
# to, which this toolchain's rustdoc warns about. Drop the exception once they are plain links.
#
# The tests run on a 16 MiB thread stack: a few inspector tests overflow the default 2 MiB test
# thread in a debug build (`next/evm2-fork.md` of megaeth-labs/mega-evm, "Rules for the next
# rebase").
set -euo pipefail

kind=${1:?usage: checks.sh <lint|test>}
toolchain=${FORK_TOOLCHAIN:?FORK_TOOLCHAIN must name the toolchain}
cd "$(dirname "$0")/../.."

run() {
  printf '+ %s\n' "$*"
  "$@"
}

case "$kind" in
  lint)
    run cargo "+$toolchain" fmt --all --check
    run cargo "+$toolchain" clippy --workspace --all-features --all-targets -- -D warnings
    run env RUSTDOCFLAGS="-D warnings -A rustdoc::redundant_explicit_links" \
      cargo "+$toolchain" doc --workspace --all-features --no-deps --document-private-items
    ;;
  test)
    run env RUST_MIN_STACK="${RUST_MIN_STACK:-16777216}" \
      cargo "+$toolchain" nextest run --workspace --all-features --profile ci
    ;;
  *)
    echo "usage: checks.sh <lint|test>" >&2
    exit 2
    ;;
esac
