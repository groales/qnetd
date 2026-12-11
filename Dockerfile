FROM debian:trixie-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        corosync-qnetd \
        openssh-server \
        libnss3-tools \
        ca-certificates \
        util-linux \
        procps \
    && rm -rf /var/lib/apt/lists/*

COPY entrypoint.sh /entrypoint.sh

RUN chmod 0755 /entrypoint.sh

EXPOSE 22/tcp 5403/tcp

ENTRYPOINT ["/entrypoint.sh"]
