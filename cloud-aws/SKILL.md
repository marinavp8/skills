---
name: cloud-aws
description: "Provisiona infraestructura en AWS con Terraform: VPC, EC2, Security Groups, IP elástica, S3 privado + CloudFront, RDS e IAM mínimo. Úsala para proyectos que usen servicios de AWS (para una VM spot usar vm-hypervisor con --cloud aws)."
---

# AWS con Terraform

## Preguntar
Perfil, región, presupuesto máximo, cuánto tiempo estará activo.

## Procedimiento
1. `aws sts get-caller-identity --profile <perfil>`.
2. Estado y variables fuera de git; etiquetas `Project` y `ManagedBy` en todos los recursos.
3. Red: subredes privadas para datos; entrada solo en los puertos necesarios.
4. S3 con bloqueo de acceso público y CloudFront con OAC; URLs firmadas para contenido privado.
5. `terraform plan`, enseñar coste (ojo con NAT Gateway, RDS, IPs) y esperar confirmación.
6. Dejar alarma de presupuesto y el comando de destrucción.

## Límites
Sin claves de acceso en código ni usuarios con `AdministratorAccess` para apps. `apply`/`destroy` siempre confirmados.
