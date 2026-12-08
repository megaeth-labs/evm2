#!/usr/bin/env bash
# Installs LLVM for the fork's JIT crates on an Ubuntu runner, from apt.llvm.org.
#
# Usage: install-llvm.sh [version]
#   version defaults to 23, the LLVM the JIT's llvm-sys binds. Installs what the build and the tests
#   use from LLVM:
#   - the development libraries and llvm-config (llvm-$v-dev, libpolly-$v-dev), which llvm-sys
#     links against;
#   - the tools (llvm-$v-tools), for FileCheck, which the JIT's codegen tests run;
#   - lld (lld-$v), for ld.lld: the JIT's linker passes -fuse-ld=lld to cc on every target but
#     Apple's, and its test links with cc, gcc and clang.
#   Then checks that llvm-config, FileCheck and ld.lld are in LLVM's bin directory, exports
#   LLVM_SYS_<major><minor>_PREFIX, and puts that bin directory on the PATH of the later steps,
#   where cc -fuse-ld=lld finds ld.lld: lld-$v installs it there, and only a versioned
#   ld.lld-$v in /usr/bin. Leaves the image's default compilers alone.
set -euo pipefail

v=${1:-23}
codename=$(lsb_release -cs)

sudo install -d -m 0755 /etc/apt/keyrings
wget -qO- https://apt.llvm.org/llvm-snapshot.gpg.key | sudo tee /etc/apt/keyrings/apt.llvm.org.asc > /dev/null
echo "deb [signed-by=/etc/apt/keyrings/apt.llvm.org.asc] http://apt.llvm.org/$codename/ llvm-toolchain-$codename-$v main" |
  sudo tee "/etc/apt/sources.list.d/llvm-$v.list" > /dev/null
sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends "llvm-$v-dev" "llvm-$v-tools" "libpolly-$v-dev" "lld-$v"

config=llvm-config-$v
prefix=$("$config" --prefix)
major_minor=$("$config" --version | awk -F. '{ print $1 $2 }')
echo "LLVM $("$config" --version) at $prefix"
for tool in llvm-config FileCheck ld.lld; do
  if [ ! -x "$prefix/bin/$tool" ]; then
    echo "install-llvm.sh: $prefix/bin/$tool is missing after the install" >&2
    exit 1
  fi
done
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "LLVM_SYS_${major_minor}_PREFIX=$prefix" >> "$GITHUB_ENV"
fi
if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$prefix/bin" >> "$GITHUB_PATH"
fi
