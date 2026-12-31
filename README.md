# Code 212 Projets — Du dépôt Git au Product Label

Projet Java 17 / Maven présentant une chaîne de livraison par étapes. Les Chantiers 01 à 03 fournissent PostgreSQL/Flyway, les contrats Pact, puis l’application HTTP, l’image Docker, le SBOM et la provenance de build. Le Chantier 04 ajoute les manifests de test et une démonstration locale de déploiement/rollback.

## Prérequis

- JDK 17 et Maven 3.9 ou compatible.
- Git.
- Windows PowerShell 5.1 (les scripts CI existants sont en PowerShell).
- Pour les tests d’intégration du Chantier 01, Docker Desktop avec l’image `postgres:16-alpine` disponible localement. `TESTCONTAINERS_RYUK_DISABLED=true` évite le sidecar Ryuk lorsque l’environnement réseau ne permet pas de le télécharger.

Kubernetes, Argo CD et Jenkins ne sont pas requis pour la démonstration locale du Chantier 04. Le script lance l’application Java comme processus local et interroge son endpoint HTTP. Il journalise explicitement `LOCAL_PROCESS_SIMULATION`; il ne prétend pas appliquer un objet Kubernetes.

## Vérifier les Chantiers 01 à 03

```powershell
$env:TESTCONTAINERS_RYUK_DISABLED = 'true'
mvn -B clean verify
Remove-Item Env:TESTCONTAINERS_RYUK_DISABLED
```

Le build exécute les tests unitaires, les contrats Pact et l’intégration PostgreSQL Testcontainers. Les étapes d’image du Chantier 03 restent dans `Jenkinsfile`, `ci/image.ps1` et `ci/verify.ps1`; elles nécessitent un moteur Docker, un registre joignable à `localhost:5000` et les accès réseau nécessaires pour obtenir les images de base.

## Chantier 04 — Déploiement et rollback GitOps

Les configurations V2 et V3 se trouvent dans `gitops/testing/v2` et `gitops/testing/v3`. Elles contiennent chacune un Deployment et un Service, avec `/health` en probes readiness et liveness. Les références `image: ...@sha256:...` présentes ici sont des **identifiants synthétiques de simulation**. Elles ne proviennent pas d’un push de l’image C03 et ne doivent pas être utilisées pour un vrai cluster. Pour un déploiement réel, remplacez-les par le `repo@sha256:...` issu de `target/provenance.json`, après publication réussie par le Chantier 03.

Le Jenkinsfile expose le paramètre `RUN_GITOPS_LOCAL_SIMULATION`, désactivé par défaut. Lorsqu’il est activé, Jenkins exécute la même simulation locale après la vérification du digest C03; le nom de l’étape et les journaux conservent la distinction entre simulation et déploiement Kubernetes.

Exécuter V2, le candidat V3, puis le rollback vers V2 :

```powershell
mvn -B package
powershell -ExecutionPolicy Bypass -File .\ci\gitops.ps1 -Mode Demo
Invoke-RestMethod http://127.0.0.1:18080/health
```

Le script lit les manifests, vérifie le format du digest ainsi que les deux probes, démarre le processus Java avec la version et le digest déclarés, puis effectue une vraie requête HTTP sur `/health`. Chaque application augmente la révision de déploiement et consigne le SHA Git courant, l’image désirée, l’image annoncée par le processus et la réponse de santé. Le scénario garde V2 actif après le rollback.

Commandes séparées :

```powershell
powershell -ExecutionPolicy Bypass -File .\ci\gitops.ps1 -Mode Apply -Version V2
powershell -ExecutionPolicy Bypass -File .\ci\gitops.ps1 -Mode Apply -Version V3
powershell -ExecutionPolicy Bypass -File .\ci\gitops.ps1 -Mode Rollback
powershell -ExecutionPolicy Bypass -File .\ci\gitops.ps1 -Mode Verify
powershell -ExecutionPolicy Bypass -File .\ci\gitops.ps1 -Mode Stop
```

Les événements réels du dernier scénario sont conservés dans `docs/reports/chantier-04/deployment-events.jsonl` et sa sortie dans `docs/reports/chantier-04/execution.log`. `target/gitops/state.json` conserve l’état courant local et est régénéré à chaque démonstration.

### Exécuter le scénario depuis Jenkins

Le pipeline dédié se trouve dans `ci/Jenkinsfile.chantier-04`. Il réutilise `ci/gitops.ps1 -Mode Demo`, vérifie les événements V2 → V3 → rollback V2 et relit réellement `http://127.0.0.1:18080/health`. Il s’agit toujours d’une **simulation GitOps locale par processus Windows**, sans déploiement Kubernetes ni Argo CD.

Le contrôleur Jenkins Docker (`http://localhost:8081`) ne contient pas PowerShell. Un administrateur Jenkins doit d’abord créer un nœud permanent entrant Windows nommé `windows-powershell`, avec l’étiquette `windows-powershell`, un exécuteur et un dossier distant de travail. Depuis une session PowerShell interactive sur ce poste, lancer l’agent entrant en utilisant l’adresse `http://localhost:8081`, le nom du nœud et le secret affiché par Jenkins pour ce nœud. Garder ce secret dans la commande locale ou le presse-papiers privé; ne pas l’ajouter au dépôt ni aux captures. Le port entrant `50000` doit être accessible depuis le poste Windows. Java 17, Git, Maven et PowerShell doivent être disponibles sur l’agent.

Créer ensuite un job **Pipeline** nommé `Chantier-04-GitOps`. Dans la définition du pipeline, choisir **Pipeline script from SCM**, configurer le dépôt Git et une branche qui contient ces changements, puis définir le script path à `ci/Jenkinsfile.chantier-04`. Les fichiers ajoutés ici doivent être présents dans le checkout Jenkins : comme ils sont locaux et non publiés, cette étape nécessite une publication autorisée vers une branche accessible par Jenkins, ou une configuration équivalente qui fournit ces fichiers à l’agent. Enregistrer et choisir **Build Now**. Les stages doivent réussir jusqu’à **Archiver les preuves C04**; le build expose les quatre fichiers C04 dans **Artifacts**. Le stage de vérification échoue si les événements ou l’état final diffèrent de V2/V3/V2, si `/health` ne retourne pas V2 sain en révision 3, ou si une preuve manque.

Pour les captures, ouvrir le build Jenkins terminé et prendre des captures réelles de (1) la vue **Stages** avec tous les stages en succès, (2) la console autour des lignes de vérification V2, V3, rollback V2 et `/health`, et (3) la section **Artifacts** listant les quatre preuves. Enregistrer les PNG dans `docs/screenshots/chantier-04/` sans faire apparaître le secret de l’agent, des mots de passe ou des jetons. Les captures doivent provenir de l’exécution réelle du job; ne pas en fabriquer.

## Limites d’exécution relevées

La simulation ne nécessite ni Kubernetes ni Argo CD. La disponibilité de Docker seule ne suffit pas à exécuter les étapes d’image : si Docker Hub ou le registre local n’est pas joignable, aucun digest de registre C03 ne peut être attesté. Dans ce cas, les identifiants synthétiques des manifests permettent uniquement de démontrer la logique désiré/actuel, les révisions, le rollback et la santé HTTP locale.

## Chantier 05 — Bloquer une version dégradée

Le même serveur Java peut être lancé en variante `stable` ou `degraded` avec `APP_VERSION`/`APP_VARIANT`. `APP_RESPONSE_DELAY_MS` (0 par défaut) ajoute un délai à la réponse `GET /health`; l’endpoint continue à répondre `UP`. Le code applicatif reste commun aux deux variantes.

`ci/performance-config.json` configure 120 requêtes `GET /health` par variante, une concurrence de 6, une fenêtre de 10 secondes, au moins 120 requêtes observées, un timeout de requête de 3 secondes et un P95 maximal de 250 ms. Le seuil est un garde-fou explicite pour cet exercice local, pas un SLO de production; la variante dégradée injecte 350 ms pour traverser ce seuil avec marge. L’évaluateur retourne `INSUFFICIENT_DATA` tant que la durée ou le minimum de requêtes manque, rejette tout taux d’erreur non nul et utilise le P95 comme métrique de latence principale.

Après `mvn -B clean verify`, le scénario local se lance avec :

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\ci\performance.ps1
```

Il construit une image locale depuis le `Dockerfile` existant, démarre deux conteneurs distincts sur des ports hôtes attribués dynamiquement, applique la même charge aux deux, attend `ACCEPTED` pour stable et `REJECTED` pour degraded, vérifie que stable répond toujours, puis supprime uniquement ses conteneurs étiquetés C05. Le rapport qualifie cette exécution de **SIMULATION DU DÉPLOIEMENT PROGRESSIF — DEUX CONTENEURS LOCAUX**. Aucun contexte Kubernetes n’est requis et le résultat ne représente pas Argo Rollouts.

Le pipeline indépendant est `ci/Jenkinsfile.chantier-05`. Créer le job Pipeline `Chantier-05-Performance` avec **Pipeline script from SCM**, le checkout de la branche C05 et le script path `ci/Jenkinsfile.chantier-05`. Il utilise le label Jenkins `windows-powershell`, exécute `mvn -B clean verify`, lance l’expérience locale et archive les six fichiers de `docs/reports/chantier-05/`. Le rejet attendu de la variante dégradée est un succès du pipeline si la stable est acceptée, la candidate rejetée et le nettoyage vérifié.

Les mesures réellement observées, décisions horodatées, configuration, CSV et console se trouvent dans `docs/reports/chantier-05/`. Les captures Jenkins sont manuelles; voir `docs/screenshots/chantier-05/README.md`. Aucune provenance d’image C03 n’est nécessaire à cette simulation, et l’image locale créée ne revendique aucun digest de registre.

## Chantier 06 — Delivery Metrics

Le job indépendant `ci/Jenkinsfile.chantier-06` mesure les commits observés, les builds Maven et les déploiements effectivement consignés en recette. Il exige un agent `windows-powershell` avec JDK 21, Maven, Git et Docker; le projet reste compilé en release Java 17. Il exporte les événements et les résultats dans `docs/reports/chantier-06/`. Un build Maven ne compte jamais comme un déploiement.

Créer un job Jenkins **Pipeline** nommé `Chantier-06-Delivery-Metrics`, utiliser **Pipeline script from SCM** et le script path `ci/Jenkinsfile.chantier-06`. Une comparaison valide nécessite un snapshot `before` réellement obtenu avec le pipeline antérieur, puis un run `after` avec une fenêtre de même durée (les deux bornes UTC peuvent différer) et le snapshot avant dans `C06_BEFORE_SNAPSHOT_PATH`. Le paramètre `C06_PHASE` ne prouve pas à lui seul qu'une exécution a eu lieu avant l'amélioration; le calculateur rejette les fenêtres de durées différentes. Les événements de déploiement réels peuvent être fournis via `C06_DEPLOYMENT_EVENTS_PATH` ou `C06_HISTORICAL_EVENTS_PATH` comme JSONL conforme au schéma dans `configuration.json`.

Les fichiers C06 présents dans cette branche ne sont pas publiés. Jenkins ne pourra lire le script SCM qu'après publication autorisée de cette branche ou fourniture des mêmes fichiers au workspace par une configuration équivalente; aucun commit ni push n'a été effectué.

Le dépôt actuellement disponible ne contient ni PDF du cahier des charges ni CSV de référence C06 ni événements de déploiement en recette. Le scénario unitaire vérifie l’arithmétique d’un cas V2 de 13 minutes et l’exclusion explicite de V1, mais cela ne prouve pas le résultat du CSV manquant. La fréquence sera calculée à partir des événements réellement fournis; sans historique de déploiement, le rapport le signale comme couverture d’événements absente et non comme preuve d’absence de livraisons. Le protocole de capture est dans `docs/screenshots/chantier-06/README.md`.
