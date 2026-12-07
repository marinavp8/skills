---
name: automatizacion-puesto
description: "Automatiza tareas de oficina con IA: triaje de correo, resumen de reuniones, extracción de contratos y facturas, informes, agenda, chatbot de wiki, onboarding y flujos n8n."
---

# Automatización del puesto de trabajo

## Preguntar
Entrada, salida, frecuencia, quién revisa y qué datos personales hay.

## Procedimiento
1. Describir el proceso manual actual y un ejemplo real anonimizado.
2. Elegir lo más simple: script programado, n8n (autoalojado con `docker-traefik`) o agente.
3. Permisos mínimos (OAuth de solo lectura al principio).
4. Salida estructurada y validada; revisión humana antes de enviar, pagar o dar de alta.
5. Registro de lo hecho, reintentos sin duplicados y aviso cuando falle.

## Límites
Por defecto generar borradores: nunca enviar correos, invitaciones ni crear cuentas sin aprobación. Avisar antes de grabar o transcribir reuniones.
