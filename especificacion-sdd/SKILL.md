---
name: especificacion-sdd
description: "Convierte una idea en especificación verificable: casos de uso, criterios Given/When/Then, invariantes, ADRs, plan de tareas y evals. Úsala ANTES de programar cualquier proyecto o cuando se pida especificar, SDD, criterios de aceptación o evaluar un agente."
---

# Especificar antes de construir

## Procedimiento
1. Entrevistar: problema, usuarios, qué queda fuera, restricciones.
2. Escribir en `specs/`:
   - `spec.md`: casos de uso (flujo principal, alternativos, límites)
   - `aceptacion.feature`: Given/When/Then medibles
   - `invariantes.md`: lo que nunca puede romperse, con tests de propiedades
   - `adr/NNN-titulo.md`: contexto, alternativas, decisión, consecuencias
   - `plan.md`: elefantes (difíciles de revertir, los decide la persona) y peces (pequeños y verificables)
3. Validar la spec con el usuario antes de escribir código.
4. Cada criterio, un test. Para agentes y prompts: casos positivos y negativos, rúbrica y umbral, ejecutados en CI.
5. Reglas que deban cumplirse siempre: hooks, no solo instrucciones.

## Hecho cuando
Todo requisito tiene un criterio comprobable y no quedan "rápido", "fácil" o "robusto" sin número.
