---
name: identidad-oidc
description: "Configura Keycloak y SSO: realms, clientes OIDC, PKCE, roles, MFA, federación con Google/GitHub, protección de APIs por JWT y forward-auth en Traefik. Úsala cuando se pida login, SSO, autenticación o autorización."
---

# Identidad con Keycloak

## Preguntar
Apps a proteger, URLs de redirección, roles, proveedores externos, MFA.

## Procedimiento
1. Keycloak + PostgreSQL con Compose detrás de Traefik (skill `docker-traefik`), con HTTPS.
2. Realm propio (no usar `master`) exportado a JSON versionado, sin secretos.
3. Cliente por app: SPA = público con Authorization Code + PKCE; backend = confidencial.
4. API: validar firma (JWKS), `iss`, `aud`, `exp` y roles en cada petición.
5. Apps sin OIDC: `oauth2-proxy` como forward-auth de Traefik.

## Hecho cuando
Tests de: login correcto, token caducado (401), rol insuficiente (403), redirect no registrado rechazado.

## Límites
Sin flujo implícito ni password grant. Redirect URIs exactas, sin comodines.
