---
name: seguridad-laboratorio
description: "Auditoría defensiva sobre sistemas propios: dependencias (Trivy, Grype, OSV), SBOM y firma (Syft, Cosign), secretos y SAST (Gitleaks, Semgrep), Renovate y análisis de tráfico (Wireshark, Zeek, Suricata, mitmproxy)."
---

# Seguridad (laboratorio propio)

## Antes de nada
Confirmar que los sistemas, redes y apps son del usuario o hay autorización escrita.

## Código y cadena de suministro
`trivy fs .` · `osv-scanner -r .` · `syft . -o cyclonedx-json` · `gitleaks detect` · `semgrep scan` · firma con `cosign`.
En CI (`gitlab-cicd`): bloquear por vulnerabilidades críticas con excepciones justificadas y con caducidad.

## Tráfico
Laboratorio aislado en VMs (`vm-hypervisor`). Capturar solo tráfico propio; Suricata en modo IDS antes que IPS para no cortar el acceso. Centralizar en Loki/Grafana (`observabilidad`).

## Hecho cuando
Informe con hallazgo, severidad, evidencia y remediación.

## Límites
No escanear ni interceptar sistemas de terceros. Las capturas pueden contener credenciales: no subirlas al repo ni a servicios externos.
