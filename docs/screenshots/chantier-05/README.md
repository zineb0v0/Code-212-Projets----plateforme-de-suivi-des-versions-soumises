# Captures du Chantier 05

Ces captures doivent provenir d’une exécution réelle du job Jenkins `Chantier-05-Performance`. Ne pas fabriquer ni retoucher une capture, et ne pas afficher de mot de passe, jeton ou secret d’agent. Enregistrer les PNG dans ce dossier.

1. **`01-pipeline-success.png`** — page du build terminé montrant le résultat Jenkins `SUCCESS` et les quatre stages en succès.
2. **`02-stable-measures.png`** — console ou artifact `performance-comparison.csv` montrant 120 requêtes, succès/erreurs, moyenne, P95, seuil et `ACCEPTED` pour `stable`.
3. **`03-degraded-rejection.png`** — même exécution, montrant la mesure `degraded`, son P95 au-dessus du seuil et `REJECTED` dans le journal de décision.
4. **`04-stable-still-accessible.png`** — section `stableAvailabilityAfterRejection` de `performance-results.json` montrant `accessibleAfterCandidateRejection: true` et la réponse `UP`.
5. **`05-archived-evidence.png`** — section Artifacts listant `performance-results.json`, `performance-comparison.csv`, `decision-log.jsonl`, `execution.log`, `observed-results.md` et `configuration.json`.

Le rapport qualifie le scénario de **SIMULATION DU DÉPLOIEMENT PROGRESSIF — DEUX CONTENEURS LOCAUX**. Ces captures ne prouvent pas une exécution Argo Rollouts ou Kubernetes.
