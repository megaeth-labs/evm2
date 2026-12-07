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
#
# The repository's signing key is fetched over https into a throwaway GnuPG home, and only the key
# with the fingerprint apt.llvm.org publishes (KEY_FINGERPRINT) is exported from there into apt's
# keyring, so nothing else the download holds reaches apt. The packages come over https. The key
# fetch and apt retry transient network errors. Needs curl and gpg, which the runner image has.
set -euo pipefail

# The apt.llvm.org signing key, "6084 F3CF 814B 57C1 CF12 EFD5 15CF 4D18 AF4F 7421" on
# https://apt.llvm.org/. Change it only when apt.llvm.org announces a new key.
KEY_FINGERPRINT=6084F3CF814B57C1CF12EFD515CF4D18AF4F7421
KEY_URL=https://apt.llvm.org/llvm-snapshot.gpg.key

v=${1:-23}
codename=$(lsb_release -cs)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

apt_get() {
  sudo apt-get -o Acquire::Retries=3 "$@"
}

gpg_tmp() {
  GNUPGHOME="$work/gnupg" gpg --batch "$@"
}

# The key: imported into a throwaway GnuPG home, from which only the pinned key is exported.
curl --proto '=https' --tlsv1.2 -fsSL --retry 5 --retry-all-errors --retry-delay 2 -o "$work/download.asc" "$KEY_URL"
install -d -m 0700 "$work/gnupg"
# Whatever else the download holds stays in the throwaway home; a block gpg refuses does not matter
# as long as the pinned key is there.
gpg_tmp --import "$work/download.asc" || true
if ! gpg_tmp --list-keys --with-colons "$KEY_FINGERPRINT" > /dev/null 2>&1; then
  echo "install-llvm.sh: $KEY_URL does not hold the key $KEY_FINGERPRINT" >&2
  exit 1
fi
gpg_tmp --export "$KEY_FINGERPRINT" > "$work/apt.llvm.org.gpg"
# The exported keyring must be exactly the pinned key (its subkeys and signatures come with it).
if ! listing=$(gpg_tmp --show-keys --with-colons "$work/apt.llvm.org.gpg"); then
  echo "install-llvm.sh: the exported key cannot be listed" >&2
  exit 1
fi
primaries=$(awk -F: '$1 == "pub" { primary = 1; next } $1 == "fpr" && primary { print $10; primary = 0 }' <<< "$listing")
if [ "$primaries" != "$KEY_FINGERPRINT" ]; then
  echo "install-llvm.sh: the exported keyring holds the primary keys [$(echo "$primaries" | paste -sd ' ' -)], not exactly $KEY_FINGERPRINT" >&2
  exit 1
fi
echo "apt.llvm.org key $primaries exported from $KEY_URL"
sudo install -d -m 0755 /etc/apt/keyrings
sudo install -m 0644 "$work/apt.llvm.org.gpg" /etc/apt/keyrings/apt.llvm.org.gpg
echo "deb [signed-by=/etc/apt/keyrings/apt.llvm.org.gpg] https://apt.llvm.org/$codename/ llvm-toolchain-$codename-$v main" |
  sudo tee "/etc/apt/sources.list.d/llvm-$v.list" > /dev/null

apt_get update -qq
apt_get install -y --no-install-recommends "llvm-$v-dev" "llvm-$v-tools" "libpolly-$v-dev" "lld-$v"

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
