#!/bin/sh
# openssh/test.sh — runs on the Solaris 7 VM after pkgadd of SSTossh.
# Exit 0 = pass; non-zero = fail.

set -e
SST_PREFIX="${SST_PREFIX:-/opt/sst}"
SSH=${SST_PREFIX}/bin/ssh
SSHD=${SST_PREFIX}/sbin/sshd

for binary in "$SSH" "$SSHD"; do
    [ -x "$binary" ] || { echo "FAIL: $binary not executable"; exit 1; }
    file "$binary" | grep -qi sparc \
        || { echo "FAIL: $binary is not SPARC ELF: $(file $binary)"; exit 1; }
done

$SSH -V 2>&1 | head -1
$SSHD -V 2>&1 | head -1 || true   # sshd -V exits non-zero on some builds
echo "PASS: openssh smoke test"
