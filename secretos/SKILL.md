---
name: secretos
description: "Gestiona secretos de un proyecto: .env y .env.example, variables protegidas de CI y OpenBao (KV, secretos dinámicos de base de datos, SSH efímero). Úsala cuando haya contraseñas, tokens o claves de por medio o se pida instalar OpenBao/Vault."
---

# Secretos

## Elegir nivel
1. Un solo servidor: `.env` en el host (`chmod 600`), valores con `openssl rand -base64 32`.
2. CI/CD: variables enmascaradas y protegidas; autenticación OIDC antes que tokens fijos.
3. Varios servicios o rotación: OpenBao.

## Procedimiento
1. Inventariar qué secretos hay y quién los necesita.
2. Revisar fugas: `gitleaks detect` (incluye el historial).
3. OpenBao: desplegar con Compose, `operator init` y unseal **por el usuario**, política mínima por app, KV v2 y motor `database` para credenciales con TTL.
4. Referencia de laboratorio: `videos/seguridad/openbao/proyecto`.

## Hecho cuando
`.env.example` sin valores reales, gitleaks limpio y la app arranca leyendo los secretos.

## Límites
No mostrar valores en la conversación. Las claves de unseal y el root token no los guarda el agente. Si hay una fuga, rotar; borrar el commit no basta.
