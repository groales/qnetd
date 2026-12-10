#!/bin/sh
set -eu

QNETD_DIR=/etc/corosync/qnetd
SSH_DATA_DIR=/data/ssh

mkdir -p "$QNETD_DIR" "$SSH_DATA_DIR" /run/sshd /tmp/corosync-qnetd
chown qnetd:qnetd /tmp/corosync-qnetd
chown -R qnetd:qnetd "$QNETD_DIR"
chmod 0700 "$QNETD_DIR"
chown root:root "$SSH_DATA_DIR"
chmod 0700 "$SSH_DATA_DIR"

if [ ! -e "$SSH_DATA_DIR/authorized_keys" ]; then
    install -o root -g root -m 0600 /dev/null "$SSH_DATA_DIR/authorized_keys"
fi
chown root:root "$SSH_DATA_DIR/authorized_keys"
chmod 0600 "$SSH_DATA_DIR/authorized_keys"

if [ ! -s "$SSH_DATA_DIR/ssh_host_ed25519_key" ]; then
    ssh-keygen -q -t ed25519 -N '' -f "$SSH_DATA_DIR/ssh_host_ed25519_key"
fi
chown root:root "$SSH_DATA_DIR"/ssh_host_*_key "$SSH_DATA_DIR"/ssh_host_*_key.pub
chmod 0600 "$SSH_DATA_DIR"/ssh_host_*_key
chmod 0644 "$SSH_DATA_DIR"/ssh_host_*_key.pub

if [ ! -f "$QNETD_DIR/nssdb/cert9.db" ] && [ ! -f "$QNETD_DIR/nssdb/cert8.db" ]; then
    corosync-qnetd-certutil -i
fi

# The NSS database is state, not a read-only image default: never overwrite it.
chown -R qnetd:qnetd "$QNETD_DIR"
chmod 0700 "$QNETD_DIR" "$QNETD_DIR/nssdb"

/usr/sbin/sshd -D -e &
exec runuser -u qnetd -- corosync-qnetd -4 -f -s required -c on -S lock_file=/tmp/corosync-qnetd/corosync-qnetd.pid,local_socket_file=/tmp/corosync-qnetd/corosync-qnetd.sock
