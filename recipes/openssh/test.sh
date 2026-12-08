#!/bin/sh
set -eu
prefix=${SST_PREFIX:-/opt/sst}
"$prefix/bin/ssh" -V
"$prefix/bin/ssh" -G -T -F /dev/null 127.0.0.1 >/dev/null
umask 077
work=${TMPDIR:-/tmp}/sst-ssh-test-$$
mkdir "$work"
trap 'rm -rf "$work"' 0
trap 'exit 1' 1 2 15
"$prefix/bin/ssh-keygen" -q -t ed25519 -N '' -f "$work/hostkey"
"$prefix/bin/ssh-keygen" -lf "$work/hostkey.pub" >/dev/null
"$prefix/sbin/sshd" -t -f /dev/null -h "$work/hostkey"
echo 'OpenSSH client, key generation and offline daemon configuration checks passed'
