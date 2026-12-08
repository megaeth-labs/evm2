#!/usr/bin/env bash
# Installs LLVM for the fork's JIT crates on an Ubuntu runner, from apt.llvm.org.
#
# Usage: install-llvm.sh [version]
#   version defaults to 23, the LLVM the JIT's llvm-sys binds. Installs the development libraries
#   (llvm-sys links against them) and the tools (FileCheck, which the JIT's codegen tests run),
#   then exports LLVM_SYS_<major><minor>_PREFIX and puts LLVM's bin directory on the PATH of the
#   later steps. Leaves the image's default compilers alone.
set -euo pipefail

v=${1:-23}
codename=$(lsb_release -cs)

sudo install -d -m 0755 /etc/apt/keyrings
wget -qO- https://apt.llvm.org/llvm-snapshot.gpg.key | sudo tee /etc/apt/keyrings/apt.llvm.org.asc > /dev/null
echo "deb [signed-by=/etc/apt/keyrings/apt.llvm.org.asc] http://apt.llvm.org/$codename/ llvm-toolchain-$codename-$v main" |
  sudo tee "/etc/apt/sources.list.d/llvm-$v.list" > /dev/null
sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends "llvm-$v-dev" "llvm-$v-tools" "libpolly-$v-dev"

config=llvm-config-$v
prefix=$("$config" --prefix)
major_minor=$("$config" --version | awk -F. '{ print $1 $2 }')
echo "LLVM $("$config" --version) at $prefix"
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "LLVM_SYS_${major_minor}_PREFIX=$prefix" >> "$GITHUB_ENV"
fi
if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$prefix/bin" >> "$GITHUB_PATH"
fi
