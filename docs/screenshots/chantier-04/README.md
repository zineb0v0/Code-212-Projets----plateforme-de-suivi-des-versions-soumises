# Captures du Chantier 04

La session d’exécution ne dispose pas d’un handle de bureau valide : la capture native `CopyFromScreen` a échoué. Aucun PNG vide ou reconstitué n’est conservé. Les sorties réellement obtenues sont dans `docs/reports/chantier-04/`.

Pour produire les captures demandées sur un poste interactif, ouvrir PowerShell à la racine du dépôt et enregistrer chaque vue avec `Win+Shift+S` dans ce dossier :

1. **`01-v2-configuration-3755dfb.png`** — exécuter `Get-Content .\gitops\testing\v2\deployment.yaml`; la capture montre le Deployment V2, son SHA simulé et ses probes.
2. **`02-v3-configuration-3755dfb.png`** — exécuter `Get-Content .\gitops\testing\v3\deployment.yaml`; la capture montre la configuration candidate V3 distincte.
3. **`03-deployment-revision-digest-3755dfb.png`** — exécuter `Get-Content .\target\gitops\state.json`; la capture montre la révision 3, le SHA Git et les images désirée/observée.
4. **`04-rollback-execution-3755dfb.png`** — exécuter `Get-Content .\docs\reports\chantier-04\execution.log`; cadrer les lignes `ROLLBACK`, `revision=3` et `VERIFIED`.
5. **`05-health-after-rollback-3755dfb.png`** — exécuter `Invoke-RestMethod http://127.0.0.1:18080/health | Format-List`; la capture doit montrer `UP`, V2 et la révision 3.

Les valeurs de digest affichées sont des identifiants de simulation. Le SHA `3755dfb` est le commit local qui contient les manifests et le simulateur.
