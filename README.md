# Corosync QNetd con Docker Compose

## Introducción

Este proyecto construye una imagen local de `corosync-qnetd`, el servicio externo de arbitraje de Corosync QDevice para clústeres Proxmox VE. QNetd se ejecuta en un contenedor Debian, requiere certificados TLS y conserva su autoridad certificadora, base NSS y claves de host SSH en `data/`.

No existe una imagen oficial de QNetd para este proyecto: la imagen se construye desde el Dockerfile usando el paquete mantenido por Debian Trixie. La comunicación QDevice usa TLS obligatorio; el puerto SSH se ofrece para que `pvecm qdevice setup` pueda ejecutar el aprovisionamiento oficial.

## Documentación oficial y decisiones

- [Proxmox VE: QDevice y configuración QNetd](https://pve.proxmox.com/pve-docs/chapter-pvecm.html#_qdevice_technical_overview)
- [Paquete Debian Trixie corosync-qnetd](https://packages.debian.org/trixie/corosync-qnetd)
- [Código fuente de Corosync QDevice/QNetd](https://github.com/corosync/corosync-qdevice)
- [Manual Trixie de corosync-qnetd](https://manpages.debian.org/trixie/corosync-qnetd/corosync-qnetd.8.en.html)
- [Manual Trixie de corosync-qnetd-certutil](https://manpages.debian.org/trixie/corosync-qnetd/corosync-qnetd-certutil.8.en.html)
- [Referencia de Docker Compose](https://docs.docker.com/reference/compose-file/)

Decisiones de configuración: se usa `debian:trixie-slim` para aproximar el entorno Debian 13 de Proxmox VE 9.3 y se instala el paquete Debian `corosync-qnetd`; el proceso QNetd se ejecuta como usuario sin privilegios y exige TLS con certificados de cliente. El socket IPC y el PID de QNetd se reubican en `/tmp/corosync-qnetd` para funcionar con la raíz de solo lectura y capacidades mínimas. En el primer arranque se inicializa la base NSS y se generan claves SSH de host si faltan. El acceso SSH de root acepta únicamente claves públicas, necesarias para el procedimiento automatizado de Proxmox; no se habilita autenticación por contraseña. Los certificados, claves SSH y autorizaciones se guardan bajo `data/` y no se incluyen en Git.

QNetd se recomienda principalmente para clústeres con un número par de nodos, especialmente clústeres de dos nodos. Proxmox advierte que los clústeres con número impar pueden tener implicaciones de disponibilidad. Sitúa este arbitraje en un equipo independiente del clúster cuando sea posible.

## Requisitos y puertos

- Docker Engine y Docker Compose en un host Linux con conectividad desde los nodos Proxmox. No alojes el árbitro en uno de los nodos del clúster.
- Este Compose usa bind mounts locales para los datos. Docker Desktop sobre Windows/NTFS puede no permitir a los procesos Linux del contenedor crear la base NSS o aplicar los permisos de claves. Despliega en un host Linux con bind mounts POSIX y permisos compatibles; si usas Docker Desktop, prueba primero los permisos reales de ambas carpetas y no desactives las protecciones del contenedor para sortearlos.
- TCP `5403`: QDevice hacia QNetd. El host publica el puerto indicado por `QNETD_PORT`.
- TCP `22`: SSH desde un nodo Proxmox para `pvecm qdevice setup`; el puerto del host debe permanecer en `22`, pues el procedimiento usa SSH estándar.
- Espacio de disco y copias de seguridad para `data/qnetd` y `data/ssh`.

Asegúrate de que TCP `22` esté libre en el host. Restringe ambos puertos mediante el firewall a las direcciones de administración y de los nodos Proxmox. No expongas SSH ni QNetd a Internet.

## Despliegue clonando con Git

Después de publicar el repositorio en un servidor Git propio, sustituye la URL de ejemplo por la URL de ese repositorio:

```bash
git clone <URL_DEL_REPOSITORIO> qnetd
cd qnetd
cp .env.example .env
```

El repositorio de este proyecto no tiene remoto configurado ni se publica automáticamente. `.env.example` contiene el valor inicial de `QNETD_PORT`; el archivo `.env` local y `data/` están excluidos del repositorio. Tras clonar, añade en `data/ssh/authorized_keys` la clave pública del usuario `root` del nodo Proxmox que realizará el alta y despliega:

```bash
mkdir -p data/qnetd data/ssh
docker compose config --quiet
docker compose up -d --pull always
docker compose ps
```

## Despliegue manual sin Git

Copia `compose.yaml`, `Dockerfile`, `entrypoint.sh` y `sshd_config` en la misma carpeta. Crea `.env` con `QNETD_PORT=5403` y crea las carpetas de datos:

```bash
mkdir -p data/qnetd data/ssh
```

Añade a `data/ssh/authorized_keys` la clave pública de root del nodo Proxmox que configurará el QDevice. Ajusta permisos de la carpeta `data/ssh` para que solo administradores puedan leerla. Después ejecuta:

```bash
docker compose config --quiet
docker compose up -d --pull always
docker compose ps
```

La primera ejecución genera automáticamente una CA y un certificado de servidor QNetd en `data/qnetd/nssdb`, además de una clave de host SSH persistente en `data/ssh`.

## Variables de entorno

- `QNETD_PORT`: puerto TCP del host publicado hacia el puerto interno `5403`; por defecto, `5403`.
- El servicio no usa variables para contraseñas ni secretos. No introduzcas credenciales privadas en el Dockerfile, Compose o `.env`.
- Compose carga `.env` del directorio del proyecto para interpolar variables. El archivo está excluido de Git.

## Persistencia y directorios

- `data/qnetd/`: base NSS, CA QNetd, certificado del servidor y certificados de clúster firmados. Respalda esta carpeta de forma segura.
- `data/ssh/authorized_keys`: claves públicas autorizadas para el acceso SSH de root.
- `data/ssh/ssh_host_ed25519_key`: clave privada de host SSH generada por el servicio. No la compartas.
- `data/ssh/ssh_host_ed25519_key.pub`: clave pública correspondiente.
- `/run` y `/tmp` son temporales y se montan como `tmpfs`; la raíz del contenedor es de solo lectura.

## Operación

Desde un nodo Proxmox con todos los nodos del clúster en línea, configura el QDevice con la IP del host que ejecuta este servicio:

```bash
pvecm qdevice setup <IP_DEL_HOST_QNETD>
pvecm status
```

En un clúster de dos nodos, el resultado de `pvecm status` debe mostrar el QDevice y el estado de quórum esperado. El QNetd no ofrece interfaz web; escucha solicitudes QDevice en TCP `5403`.

Comandos administrativos desde el directorio del proyecto:

```bash
docker compose ps
docker compose logs -f qnetd
docker compose exec qnetd corosync-qnetd-tool -p /tmp/corosync-qnetd/corosync-qnetd.sock -s
docker compose exec qnetd corosync-qnetd-tool -p /tmp/corosync-qnetd/corosync-qnetd.sock -l
```

## Actualización y parada

Para actualizar, revisa primero los cambios del código y de Debian, y luego reconstruye y recrea el servicio:

```bash
docker compose build --pull
docker compose up -d --pull always
docker compose ps
```

Para detener el servicio sin borrar sus datos:

```bash
docker compose down
```

No uses `docker compose down -v` como sustituto: los datos de este proyecto son bind mounts, pero las copias y claves persistentes deben conservarse y gestionarse explícitamente. Antes de cualquier actualización o cambio de host, respalda `data/qnetd/` y `data/ssh/` con acceso restringido. La CA de QNetd y su clave privada no deben regenerarse por accidente.

## Seguridad

- TLS y la autenticación de certificado de cliente están obligatorios en QNetd (`-s required -c on`).
- SSH solo permite root mediante claves; la autenticación por contraseña está desactivada. Autoriza solo claves públicas de administradores Proxmox de confianza.
- El contenedor elimina capacidades Linux por defecto y añade únicamente `CHOWN`, `FOWNER`, `SETGID`, `SETUID` y `NET_BIND_SERVICE` para inicializar permisos, cambiar a usuario sin privilegios y enlazar SSH al puerto interno. En Linux, restringe `data/` al administrador y al grupo de servicio con permisos compatibles con UID/GID 10001.
- La imagen usa sistema de archivos raíz de solo lectura, directorios temporales en memoria y `no-new-privileges`.
- Restringe TCP `22` y `5403` en el firewall a los nodos y redes de administración que correspondan. La configuración publica los puertos en las interfaces del host.
- Protege las copias de `data/qnetd/` y `data/ssh/`: contienen material criptográfico sensible. No incluyas claves privadas, CA ni datos de `data/` en Git.
- Este servicio de arbitraje no sustituye la planificación de quórum ni una política de copias de seguridad del clúster.
