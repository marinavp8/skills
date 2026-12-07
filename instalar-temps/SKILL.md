---
name: instalar-temps
description: "Instala Temps (temps.sh, plataforma de despliegue autoalojada) en este equipo, en un servidor Linux por SSH o en uno nuevo en la nube, y despliega el primer proyecto siguiendo la guía oficial en vivo. Úsala cuando se pida \"instala Temps\", \"monta Temps en una VM/spot\", \"set up temps\" o \"despliega esto en un Temps nuevo\". Para operar un Temps que ya existe, usa la skill temps."
---

# Instalar Temps

## 0. La guía oficial manda
Léela entera, tal cual, antes de hacer nada:

```sh
curl -fsSL https://temps.sh/agent/guide
```

Y después solo la página del destino elegido:

| Destino | Páginas, en orden |
|---|---|
| Este equipo (requiere Docker) | `/agent/guide/local` → `/agent/guide/project` |
| Servidor Linux con SSH | `/agent/guide/server` → `/agent/guide/project` |
| Servidor nuevo en la nube | `/agent/guide/new-server` → `/agent/guide/server` → `/agent/guide/project` |

- Prevalece sobre esta skill y sobre la skill `temps`, que pueden estar anticuadas. Si no se puede descargar, parar.
- Ejecutar sus comandos y scripts como están escritos, rellenando cada `<placeholder>`. No copiar scripts, versiones ni hashes de sesiones anteriores.
- Si una salida no es la que la guía espera, parar, enseñarla y proponer qué hacer.

## 1. Primera respuesta
Preguntar junto (con la herramienta de preguntas), solo lo que no se haya dicho:
1. Dónde: este equipo, un servidor con SSH (`user@host` o alias) o uno nuevo (qué proveedor).
2. Email de la cuenta de administrador. No inventarlo.

El resto se pregunta en el paso que lo necesita.

## 2. Cómo trabajar
- Un paso cada vez: una frase antes, el resultado en una o dos líneas después. Sin plan previo.
- Los comandos los ejecuta el agente; en un servidor, primero la comprobación que no cambia nada, contar lo encontrado y **confirmar una sola vez** antes de modificarlo.
- Nada que cueste dinero sin precio aprobado. "Lo más barato" no es una aprobación.
- Leer entera la salida de `install.sh` y `drop`: nada de `tail`, `head` o `grep`.
- CLI: `bunx @temps-sdk/cli@beta` (o `npx`), también donde la salida diga `temps`.
- No cambiar el código del proyecto. Si no despliega sin un cambio, explicar por qué y preguntar.

## 3. Secretos y accesos
- Contraseñas, API keys y tokens nunca pasan por el chat: ni pedirlos, leerlos, imprimirlos ni copiarlos.
- Los ejecuta el usuario en una **terminal fuera de la app** (no `!` ni panel integrado): copiar la contraseña, `login` de la CLI, aceptar la huella SSH, cualquier passphrase.
- No aceptar ni borrar host keys por él ni editar `~/.ssh/config`.
- No tocar sus contextos de Temps. El nuevo se llama como la consola (`console-203-0-113-7-sslip-io`), nunca `production`. Usar siempre `--target-context`.
- Si el servidor ya tiene Temps activo, no reinstalar: iniciar sesión y pasar al proyecto.

## 4. Orden de la instalación
1. Servidor nuevo: ofrecer en un mensaje cuenta/proyecto, región, tamaño (mín. 2 vCPU, 4 GB, 40 GB), precio leído en vivo con su fuente, y qué se crea, todo con el nombre `temps-<6 aleatorios>`.
2. Huellas SSH desde el proveedor; el usuario conecta y las compara. No conectar hasta que lo confirme.
3. Comprobación → Docker → TimescaleDB → binario verificado → configuración → servicio → certificado.
4. Entregar juntos el comando para copiar la contraseña (mismo `-p`/`-i`) y el de `login`.
5. Verificar con `whoami`, no con "ya está".
6. Desplegar el proyecto del directorio con sus servicios y secretos (`drop`). Si no hay proyecto, pedir la ruta o dar la página New project; no inventar una app salvo que la pida.
7. Comprobar que la web responde de verdad y dar las URL de consola y proyecto.
8. Ofrecer conectar Temps a la herramienta de IA **al final** (reinicia la sesión) y comprobar la conexión.

## 5. Lecciones de instalaciones reales
Probado el 2026-12-04: VM Spot `e2-standard-2` en Google Cloud, Ubuntu 24.04, dominio `<ip-con-guiones>.sslip.io`, app NestJS + PostgreSQL.

| Situación | Qué hacer |
|---|---|
| `Host key verification failed` | El usuario aún no ha aceptado la huella. Repetírsela y esperar. |
| Huellas ausentes en el puerto serie | Tardan 1-2 min: sondear con el bucle de la guía. |
| Spot | IP estática, `--instance-termination-action=STOP`. Avisar de que una interrupción tumba consola y apps, y dar el comando de arranque. |
| Precios de GCP | Usar la Cloud Billing Catalog API de la guía. Las páginas web son enormes y el HTML no dice qué región muestra. |
| `sslv3 alert handshake failure` nada más arrancar | El certificado se está emitiendo: reintentar. |
| `drop` imprime una salida enorme | Es la barra de progreso redibujada: mirar el código de salida y comprobar la web. |
| Alarma "Monitor is down" justo al desplegar | En la prueba se resolvió sola en un minuto; comprobar antes de actuar. |
| 404 a `/.env`, `/.git/config` | Escáneres de internet; llegan a los pocos minutos. |
| Telemetría a cero | La app no está instrumentada; no significa que todo vaya bien. |

## 6. Al terminar
- Decir dónde se factura, que detenida sigue cobrando disco e IP, y cómo se borra.
- Recordar: cambiar la contraseña de administrador; no hay backups de la base de datos salvo que se configuren.

## 7. Borrado
Listar por nombre lo creado, marcando qué se factura. La guía deja el borrado al usuario: darle un comando por recurso (VM y disco → IP → firewall → clave). Si pide expresamente que lo haga el agente, avisar de lo que se pierde, inspeccionar antes cada recurso, borrar solo los de ese nombre y volver a listar. `context remove` y `ssh-keygen -R` los ejecuta él.

## Prompt de partida
```text
Instala Temps (https://temps.sh) y despliega en él el proyecto de este directorio.
```
