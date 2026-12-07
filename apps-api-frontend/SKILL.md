---
name: apps-api-frontend
description: "Construye APIs (REST, GraphQL), microservicios, API gateway y microfrontends (Module Federation, Web Components) con OpenAPI, tests de contrato y E2E con Playwright. Úsala para proyectos de desarrollo de aplicaciones web."
---

# APIs, microservicios y microfrontends

## Procedimiento
1. Spec primero (`especificacion-sdd`); contrato OpenAPI o esquema GraphQL antes del código.
2. Un servicio, una base de datos. Gateway con Traefik y health checks.
3. Validar la entrada (Zod o equivalente), autorizar por recurso (`identidad-oidc`), limitar peticiones y, en GraphQL, profundidad y coste.
4. Microfrontends: cada uno compila y despliega solo; contrato explícito con el shell.
5. Tests unitarios, de contrato y E2E en CI (`gitlab-cicd`); trazas con `observabilidad`.

## Hecho cuando
`docker compose up` levanta todo desde cero y los tests pasan.

## Complementos
Skills `api-design-principles`, `frontend-design` y `agent-browser`.
