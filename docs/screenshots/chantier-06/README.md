# Captures du Chantier 06

Réaliser ces captures après une exécution réelle du job Jenkins `Chantier-06-Delivery-Metrics`. Enregistrer les PNG dans ce dossier. Ne pas fabriquer ni retoucher de résultats et ne pas afficher de secret, jeton ou mot de passe.

1. **`01-pipeline-stages.png`** — page du build Jenkins terminée avec les stages d’environnement, build/tests et métriques; montrer le résultat réel (`SUCCESS` ou échec).
2. **`02-build-and-metric-logs.png`** — console autour de `mvn -B clean verify`, du statut enregistré et des lignes `LEAD_TIME` / `DEPLOYMENT_FREQUENCY` de `execution.log`.
3. **`03-lead-time-results.png`** — artifact `lead-time-results.csv`; montrer les colonnes revision/build/version/eligibility et les éventuels motifs d’exclusion. Ne présenter 13 minutes comme un résultat observé que si les vrais événements de référence le démontrent.
4. **`04-frequency-and-period.png`** — artifact `deployment-frequency.json`; montrer bornes, durée, nombre de déploiements réussis et unité « livraisons recette réussies/jour ».
5. **`05-comparison-and-cache.png`** — artifact `before-after-comparison.csv`; montrer les statuts `OBSERVED`/`NOT_AVAILABLE`, périodes, échantillons et état du cache. Une ligne indisponible ne constitue pas une mesure.
6. **`06-archived-evidence.png`** — section Artifacts listant les événements JSONL, CSV, JSON de synthèse/configuration, rapport et journal.
7. **`07-event-export.png`** — premières lignes de `delivery-events.jsonl`, avec SHA, type, buildId, version/environnement (pour un déploiement), timestamp et statut.

Pour le côté **before**, prendre une capture distincte du pipeline antérieur à l'amélioration et télécharger son `execution-snapshot.json`. Le build **after** doit utiliser une fenêtre de même durée (avec ses propres bornes UTC) et référencer ce fichier via `C06_BEFORE_SNAPSHOT_PATH`. Le label `C06_PHASE=before` n'est pas une preuve qu'un run antérieur a réellement eu lieu; les deux captures et snapshots doivent provenir des exécutions réelles.
