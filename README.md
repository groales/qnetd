# Corosync QNetd con Docker Compose

## Descripción

Este repositorio construye una imagen local de `corosync-qnetd`, el árbitro externo QDevice para clústeres Proxmox VE. La imagen se basa en Debian Trixie y se despliega en Linux con Docker Compose. La configuración NSS, la CA y los certificados persisten en `data/`; las claves SSH de host y las claves autorizadas persisten en `ssh/`.

QNetd se ejecuta como el usuario sin privilegios `coroqnetd`. SSH permite únicamente autenticación por clave pública. No se necesita contraseña de root ni se configura autenticación por contraseña.

## Documentación y decisiones

- [Resumen técnico de QDevice en Proxmox VE](https://pve.proxmox.com/pve-docs/chapter-pvecm.html#_qdevice_technical_overview)
- [Configuración oficial QDevice-Net](https://pve.proxmox.com/pve-docs/chapter-pvecm.html#_qdevice_net_setup)
- [Paquete `corosync-qnetd` en Debian Trixie](https://packages.debian.org/trixie/corosync-qnetd)

No hay una imagen oficial de QNetd para este despliegue, por eso se construye una localmente desde Debian Trixie. El entrypoint genera la configuración SSH y una clave de host persistente, inicializa la base NSS si falta `cert9.db`, asigna los datos de QNetd a `coroqnetd`, inicia `sshd` y deja QNetd en primer plano. En Debian Trixie, `-s req -c on` exige TLS y certificados de cliente.

Proxmox recomienda QDevice especialmente para clústeres de dos nodos. Consulta la documentación oficial para evaluar la topología y las implicaciones de quorum de tu clúster.

## Requisitos y puertos

- Docker Engine y Docker Compose
- Conectividad de red desde los nodos Proxmox. Coloca el árbitro fuera de los nodos del clúster.
- TCP `5403`: conexiones TLS de QDevice a QNetd.
- TCP `22`: SSH por clave pública usado por `pvecm qdevice setup`.
- El puerto TCP `22` del host debe estar libre. Si el daemon SSH del host lo usa, cámbialo a otro puerto, abre ese puerto alternativo en el firewall y verifica el acceso en una segunda sesión antes de cerrar la actual.

Restringe TCP `22` y `5403` en el firewall a los nodos Proxmox y sistemas administrativos necesarios. No expongas estos servicios a Internet.

## Despliegue desde Git

El repositorio local no tiene remoto configurado ni se publica automáticamente. Tras publicar una copia en el servidor Git que elijas, clona el repositorio y crea los directorios persistentes:

```bash
git clone <URL_DEL_REPOSITORIO> qnetd
cd qnetd
mkdir -p data ssh
```

Añade a `ssh/authorized_keys` la clave **pública** de root del nodo Proxmox desde el que ejecutarás `pvecm qdevice setup`. Protege `ssh/` y sus claves; no pongas claves privadas en `authorized_keys`. Comprueba que TCP `22` del host esté libre.

Valida y despliega usando explícitamente el Compose base de Linux, sin cargar el override opcional de Docker Desktop:

```bash
docker compose config --quiet
docker compose up -d --pull always
docker compose ps
```

## Despliegue manual sin Git

Copia `compose.yaml`, `Dockerfile` y `entrypoint.sh` al host Linux. Crea los directorios de datos y prepara la clave autorizada:

```bash
mkdir -p data ssh
# Añade la clave pública autorizada a ssh/authorized_keys
```

Asegúrate de que los permisos POSIX de ambos directorios permiten al contenedor inicializar NSS y proteger las claves. Comprueba que el SSH del host no ocupa TCP `22` y que el firewall permite los puertos necesarios. Luego ejecuta:

```bash
docker compose config --quiet
docker compose up -d --pull always
docker compose ps
```

El primer arranque inicializa `data/nssdb` con la CA y certificados de QNetd, y genera `ssh/ssh_host_ed25519_key` si aún no existe.

## Persistencia y configuración

- `data/`: se monta en `/etc/corosync/qnetd`; `data/nssdb/` contiene la base NSS, CA, certificado del servidor y certificados de clúster. Conserva este directorio y respáldalo con acceso restringido.
- `ssh/`: se monta en `/root/.ssh`; contiene `authorized_keys` y la clave de host SSH. Conserva la clave privada de host y no la publiques.
- No se requieren variables de entorno ni archivo `.env`.
- No borres ni regeneres la CA durante actualizaciones normales. No añadas claves privadas ni datos persistentes a Git.

## Operación

Con todos los nodos del clúster en línea, ejecuta desde un nodo Proxmox:

```bash
pvecm qdevice setup <IP_DEL_HOST_QNETD>
pvecm status
```

En el estado del clúster, comprueba que el QDevice aparece conectado y que el quorum es el esperado. Para revisar QNetd desde Linux:

```bash
docker compose ps
docker compose logs -f qnetd
docker compose exec --user coroqnetd qnetd corosync-qnetd-tool -s
docker compose exec --user coroqnetd qnetd corosync-qnetd-tool -l
```

El Compose base no declara un healthcheck ni opciones de rotación de logs; usa `docker compose ps` para el estado y `docker compose logs` para consultar los registros. QNetd no proporciona una interfaz web.

## Actualización y parada

Para reconstruir la imagen con los paquetes actuales de Debian y recrear el servicio conservando los bind mounts:

```bash
docker compose build --pull
docker compose up -d --pull always
docker compose ps
```

Para detener el servicio sin borrar los datos:

```bash
docker compose down
```

Respalda `data/` y `ssh/` antes de actualizar o migrar de host. `docker compose down` conserva los bind mounts; evita eliminar manualmente esos directorios si quieres conservar la CA, los certificados y las claves SSH.

## Seguridad

- SSH de root admite solo claves públicas; no se activa autenticación por contraseña. Autoriza únicamente claves administrativas de confianza.
- QNetd requiere TLS y certificado de cliente mediante `-s req -c on`.
- El daemon QNetd se ejecuta como usuario no privilegiado `coroqnetd`. No se usa modo `privileged`, systemd, macvlan ni una IP adicional.
- Restringe TCP `22` y `5403` en el firewall a las redes y nodos que deban acceder.
- Protege las claves privadas, la CA y las copias de `data/` y `ssh/`; no las incluyas en el repositorio.

## Archivos de despliegue

Los desplegables siguientes muestran el contenido íntegro de los archivos usados en el despliegue. 

<details>
<summary>compose.yaml</summary>

```yaml
services:
  qnetd:
    build: .
    image: qnetd:trixie
    container_name: qnetd
    hostname: qnetd
    restart: unless-stopped
    ports:
      - "22:22/tcp"
      - "5403:5403/tcp"
    volumes:
      - ./data:/etc/corosync/qnetd
      - ./ssh:/root/.ssh
```

</details>

<details>
<summary>Dockerfile</summary>

```dockerfile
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
```

</details>

<details>
<summary>entrypoint.sh</summary>

```sh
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
```

</details>
