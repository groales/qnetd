#!/bin/sh

set -eu

QNETD_DIR=/etc/corosync/qnetd

mkdir -p /run/sshd /root/.ssh "$QNETD_DIR"

chmod 700 /root/.ssh

touch /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys

# Generar claves SSH persistentes
if [ ! -f /root/.ssh/ssh_host_ed25519_key ]; then
    ssh-keygen -q -t ed25519 -N "" \
        -f /root/.ssh/ssh_host_ed25519_key
fi

# Configurar SSH
cat > /etc/ssh/sshd_config <<EOF
Port 22
HostKey /root/.ssh/ssh_host_ed25519_key
PermitRootLogin prohibit-password
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
AuthorizedKeysFile .ssh/authorized_keys
Subsystem sftp internal-sftp
EOF

# Inicializar la base de datos NSS
if [ ! -f "$QNETD_DIR/nssdb/cert9.db" ]; then
    corosync-qnetd-certutil -i
fi

chown -R coroqnetd:coroqnetd "$QNETD_DIR"
chmod 0711 "$QNETD_DIR"
chmod 0700 "$QNETD_DIR/nssdb"

install -d -o coroqnetd -g coroqnetd -m 0770 \
    /run/corosync-qnetd

# Arrancar SSH
/usr/sbin/sshd

# Debian Trixie acepta "req" para exigir TLS y certificado de cliente.
# Arrancar QNetd en primer plano.
exec runuser -u coroqnetd -- \
    corosync-qnetd -f -s req -c on
