FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        corosync-qnetd \
        openssh-server \
        ca-certificates \
    && groupadd --system --gid 10001 qnetd \
    && useradd --system --uid 10001 --gid qnetd --home-dir /nonexistent --shell /usr/sbin/nologin qnetd \
    && rm -rf /var/lib/apt/lists/* /etc/corosync/qnetd/* \
    && mkdir -p /etc/corosync/qnetd /data/ssh /run/sshd /tmp/corosync-qnetd

COPY sshd_config /etc/ssh/sshd_config
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh \
    && chmod 0600 /etc/ssh/sshd_config

EXPOSE 5403/tcp 22/tcp

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD corosync-qnetd-tool -p /tmp/corosync-qnetd/corosync-qnetd.sock -s >/dev/null && test -s /run/sshd/sshd.pid && kill -0 "$(cat /run/sshd/sshd.pid)"

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
