---
name: datos-y-colas
description: "Despliega y prueba PostgreSQL (con pgvector), MongoDB, Redis, RabbitMQ o Kafka con Docker Compose o gestionados (RDS, Atlas), con backups. Úsala cuando un proyecto necesite base de datos, caché, cola o eventos."
---

# Datos y mensajería

## Preguntar
Motor, autoalojado o gestionado, volumen aproximado, si los datos importan (backups).

## Procedimiento
1. Compose con versión fijada, volumen con nombre, healthcheck y contraseña generada en el host.
2. Sin puertos publicados: acceso por red de Docker o por la skill `tunel-acceso`.
3. Usuario de aplicación con permisos mínimos y migraciones versionadas.
4. Colas: confirmaciones, reintentos con backoff, dead-letter y consumidores idempotentes.
5. Backup programado **y prueba de restauración**.

## Gestionados
RDS: subred privada y estimación de coste antes de crear. Bases pequeñas: MongoDB Atlas M0.

## Límites
No borrar volúmenes ni ejecutar `DROP` o `down -v` sin permiso explícito.
