# Chantier 04 — résultats observés

**Mode exécuté :** simulation GitOps par processus Java local. Aucun cluster Kubernetes, Argo CD, registre OCI ou contrôleur Kubernetes n’a été utilisé.

Le scénario a appliqué V2 en révision 1, V3 en révision 2, puis restauré le manifest V2 en révision 3. Les trois révisions sont liées au commit de configuration `3755dfb61b4033619c72813e1d575dde4440d90d`. Le simulateur a comparé le digest et la référence désirés à ceux retournés par l’application, puis a interrogé réellement `GET /health`; les trois réponses ont indiqué `HTTP 200`, `UP` et la version attendue. Après le rollback, une requête indépendante a de nouveau retourné V2, révision 3.

Les valeurs `sha256` des manifests sont des identifiants synthétiques propres à la simulation. Elles ne proviennent pas de `target/provenance.json`; aucun digest approuvé de registre C03 n’était disponible. Le téléchargement des images de base et de `registry:2` a échoué parce que le moteur Docker ne pouvait pas résoudre Docker Hub. Les manifests ne sont donc pas prêts à être appliqués sur un vrai cluster avant remplacement par les références `repo@sha256:...` issues d’une publication C03 réussie.

La suite `mvn -B clean verify` a réussi avec `TESTCONTAINERS_RYUK_DISABLED=true` : 1 test consommateur Pact, 1 test fournisseur Pact et 5 tests d’intégration PostgreSQL, soit 7 tests sans échec. Le script GitOps a ensuite exécuté les trois changements et les contrôles HTTP décrits ci-dessus.

Les captures PNG n’ont pas pu être prises depuis cette session : Windows a renvoyé `Descripteur non valide` à l’appel de capture d’écran du bureau. Les cinq commandes et noms de fichiers à capturer sur un poste interactif sont listés dans `docs/screenshots/chantier-04/README.md`.
