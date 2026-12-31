# Chantier 06 — Delivery Metrics

## Objectif et méthode

Le rapport mesure les commits observés, les builds et les livraisons en recette à partir d'événements JSONL horodatés. Le Lead Time est calculé par livraison : `(deployment.timestamp - commit.timestamp)` en minutes, avec le SHA exact commun à l'événement commit, au build et au déploiement. Une livraison n'est éligible que si son build référencé a réussi et si les horodatages suivent commit → build → déploiement. Les événements incomplets, les références contradictoires et les doublons conflictuels sont rejetés. V1 est explicitement exclue du Lead Time selon la règle C06; elle reste comptable dans la fréquence si une livraison réussie en recette est observée.

La Deployment Frequency est `nombre de deploymentId distincts réussis en recette / durée de la période en jours`. Les échecs, les autres environnements et les doublons du même déploiement sont exclus. Période semi-ouverte : `[2026-12-24T13:02:22.1482581+00:00, 2026-12-31T13:02:22.1482581+00:00)` (7 jours).

## Résultats observés

- Exécution `local-5ff5c93a415d41fcbea3b399edc9ce8a`; phase `after`; statut du build `success`; révision `d8e231102a5fdf521da9d90f732d5bc44ec8ef65`.
- Commits observés : 20; builds exécutés : 1; livraisons recette réussies enregistrées : 0.
- Lead Time moyen : N/D (aucun echantillon de livraison admissible enregistre).
- Deployment Frequency : 0 livraisons recette réussies/jour (0 livraison(s) enregistrée(s) sur 7 jours).
- Cache Maven avant exécution : `warm` (état du dépôt Maven local, pas un taux de hits).
- Aucune source historique ou evenement de deploiement recette n a ete fourni. Le zero indique uniquement zero evenement dans cette entree, et ne prouve pas qu aucune livraison n a eu lieu ailleurs.

## Comparaison avant / apres

Execution avant amelioration : NON DISPONIBLE; aucun snapshot historique avant n a ete fourni.

Exécution courante : commits=20, builds=1, livraisons recette réussies=0, échantillons Lead Time=0, Lead Time moyen=, Deployment Frequency=0/jour, cache=warm, période=2026-12-24T13:02:22.1482581+00:00 à 2026-12-31T13:02:22.1482581+00:00, exécutée=2026-12-31T13:02:22.1482580+00:00.

Le depot inspecte ne contenait pas le PDF de reference ni le CSV C06 annonce. Le test unitaire verifie l'arithmetique de 13 minutes sur une fixture synthetique, mais cela ne constitue pas une mesure V2 issue du CSV. Le V2=13 minutes doit etre confirme apres ajout du vrai fichier de reference et de ses evenements.

## Limites et reproduction

Aucune execution anterieure avant amelioration n'est enregistree; le fichier de comparaison marque ce cote `NOT_AVAILABLE` au lieu d'inventer des valeurs. Pour une comparaison objective, lancer une execution `before` et une execution `after` sur la meme duree et fournir a la seconde le `execution-snapshot.json` reel de la premiere via `C06_BEFORE_SNAPSHOT_PATH`. Les evenements de deploiement doivent provenir du systeme qui confirme reellement la mise en recette et etre fournis via `C06_DEPLOYMENT_EVENTS_PATH` ou `C06_HISTORICAL_EVENTS_PATH`. Un succes Maven seul n'est jamais traite comme une livraison.

Depuis la racine du depot, executer `powershell.exe -NoProfile -ExecutionPolicy Bypass -File ci\\measure-delivery-metrics.ps1 -Mode Start`, lancer le build, puis executer le meme script en mode `Finish` avec `C06_BUILD_STATUS=success` ou `failure`. Fixer `C06_OBSERVATION_DAYS` (defaut 7) ou fournir les deux bornes UTC `C06_PERIOD_START_UTC` et `C06_PERIOD_END_UTC`. Ajouter les donnees d'evenements reelles avant `Finish`. Les fichiers detailles sont `delivery-events.jsonl`, `lead-time-results.csv`, `deployment-frequency.json`, `before-after-comparison.csv`, `execution-snapshot.json`, `metrics-summary.json`, `configuration.json` et `execution.log`.
