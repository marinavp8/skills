---
name: observabilidad
description: "Añade métricas, logs y trazas con Prometheus, Grafana, Loki, OpenTelemetry y Jaeger, con alertas. Úsala cuando se pida monitorización, dashboards, trazas distribuidas o un panel unificado."
---

# Observabilidad

## Preguntar
Servicios a observar, retención, canal de alertas.

## Procedimiento
1. Empezar por las preguntas que debe responder el panel (latencia, errores, tráfico, saturación).
2. Compose: OTel Collector, Prometheus, Loki, Jaeger/Tempo, Grafana con datasources y dashboards provisionados desde ficheros.
3. Instrumentar las apps con el SDK de OpenTelemetry y propagar el contexto (`traceparent`).
4. Alertas sobre síntomas, probadas provocando el fallo.

## Hecho cuando
Una petición se ve de punta a punta en una traza y una alerta de prueba llega.

## Límites
Sin datos personales ni tokens en logs. Grafana siempre con autenticación.
