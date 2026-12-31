# Chantier 05 â€” rÃ©sultats observÃ©s

**Mode :** SIMULATION DU DÃ‰PLOIEMENT PROGRESSIF â€” DEUX CONTENEURS LOCAUX. Ce rÃ©sultat ne provient pas dâ€™un cluster Kubernetes ni dâ€™Argo Rollouts.

RÃ©vision source : `f835a7062929-dirty`. Image locale construite : `code212-projets-performance:c05-20261231120654-a782b343`. Les deux conteneurs utilisent la mÃªme image et le mÃªme endpoint `GET /health`. Chacun a reÃ§u 120 requÃªtes Ã  concurrence 6, sur une fenÃªtre dâ€™observation de 10 secondes.

| Version | SuccÃ¨s | Ã‰checs | Erreur | Moyenne (ms) | P95 (ms) | Seuil (ms) | DÃ©cision |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| stable | 120 | 0 | 0,00 % | 23.53 | 19.39 | 250.0 | ACCEPTED |
| degraded | 120 | 0 | 0,00 % | 374.38 | 402.83 | 250.0 | REJECTED |

La rÃ¨gle utilise le P95 avec un maximum de 250 ms; toute erreur HTTP entraÃ®ne aussi un rejet. Le seuil est un garde-fou dâ€™exercice local, pas un SLO de production. La variante dÃ©gradÃ©e ajoute 350 ms par rÃ©ponse. La stable a Ã©tÃ© interrogÃ©e de nouveau aprÃ¨s le rejet et a rÃ©pondu `UP`.

Les conteneurs C05 de cette exÃ©cution ont Ã©tÃ© supprimÃ©s par le bloc `finally`. Les nombres effectivement mesurÃ©s et les dÃ©cisions horodatÃ©es sont dans `performance-results.json` et `decision-log.jsonl`.


target/provenance.json was absent. The image was built locally from the project Dockerfile; its exercise tag is not a registry digest or C03 provenance.
