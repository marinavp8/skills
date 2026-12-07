---
name: gitlab-cicd
description: "Crea repositorios, ramas, merge requests y pipelines en gitlab.codecrypto.academy con glab, y despliega por SSH con Docker Compose. Úsala para proyectos con GitLab, .gitlab-ci.yml, runners o despliegue continuo, y para publicar estáticos."
---

# GitLab y CI/CD

## Preguntar
Grupo/proyecto, visibilidad (por defecto privado), tipo de app, servidor de destino.

## Procedimiento
1. `glab auth status` (host `gitlab.codecrypto.academy`). El login lo hace el usuario con `!`.
2. Crear el repo con `.gitignore` (`.env`, `*.tfstate*`, claves) y `.env.example` antes del primer commit.
3. `.gitlab-ci.yml` con etapas `lint → test → build → deploy`; imagen etiquetada con `$CI_COMMIT_SHORT_SHA`.
4. Despliegue con una clave SSH **nueva y exclusiva** de CI, guardada como variable protegida de tipo File; `known_hosts` fijado.
5. Deploy: `docker compose pull && docker compose up -d`, con health check posterior.
6. Estáticos: usar la skill `estaticos`.

## Hecho cuando
Pipeline en verde, URL respondiendo y rollback documentado (tag anterior).

## Límites
Confirmar antes de push, crear proyectos o desplegar. Nunca tokens en el repo ni en los logs.
