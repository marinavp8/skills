---
name: kubernetes
description: "Monta y usa un clúster Kubernetes (k3s en VPS o kubeadm) con ingress, cert-manager y almacenamiento persistente. Úsala cuando se pida Kubernetes, k8s, k3s, Helm o desplegar en clúster."
---

# Kubernetes

## Preguntar
Nodos (cuántos y dónde), k3s o kubeadm, almacenamiento (local, NFS, Longhorn, CSI del proveedor).

## Procedimiento
1. Nodos con `vm-hypervisor` (hipervisor propio o `--cloud`).
2. Instalar con Ansible y versión fijada. k3s trae Traefik: no instalar un segundo ingress.
3. cert-manager con `ClusterIssuer` de staging y luego producción; pedir el email.
4. Manifiestos o Helm en git; requests/limits, probes y `NetworkPolicy`.
5. Referencia: `videos/cloud/az/15` a `20` y `videos/cloud/vps/05` y `06`.

## Límites
No exponer el API server a Internet (usar `tunel-acceso`). El kubeconfig no va al repo. Confirmar el contexto antes de `kubectl delete`.
