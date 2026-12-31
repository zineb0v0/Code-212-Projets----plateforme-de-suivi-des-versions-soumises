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
