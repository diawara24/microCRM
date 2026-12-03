# Documentation technique – MicroCRM

**Auteur :** Développeur du projet  
**Option :** Scénario Orion

## 1. Introduction

MicroCRM est une application Full-Stack composée d’un front-end Angular et d’une API Spring Boot. Dans cette documentation, je décris progressivement les choix techniques réalisés pour le projet.

Le front-end communique par défaut avec l’API à l’adresse `http://localhost:8080`, configurée dans `front/src/app/config.ts`. Pour Compose, le Dockerfile remplace cette adresse au build par le port API publié par défaut sur l’hôte (`8081`). Le back-end utilise Spring Data REST et HSQLDB en mémoire pour fournir les données de démonstration.

## 2. Étapes de mise en œuvre du pipeline CI/CD

### 2.1 Structure du pipeline

Le pipeline est défini dans `.github/workflows/ci.yml`. J’ai choisi un workflow unique pour ce monorepo afin de valider ensemble le front et le back avant de construire les images. Il se déclenche sur les pull requests vers `main`, les push sur `main`, les tags commençant par `v`, une exécution planifiée chaque lundi à 02 h 17 UTC et un lancement manuel depuis GitHub Actions.

Les étapes s’exécutent dans cet ordre :

1. Récupérer tout l’historique Git, nécessaire à une analyse SonarQube Cloud complète.
2. Préparer Node.js 20 et Java 17, puis installer les dépendances Angular avec `npm ci` à partir du lockfile.
3. Exécuter les tests Angular en mode headless avec collecte de couverture, puis produire le build de production.
4. Exécuter `clean build jacocoTestReport` avec le Gradle Wrapper : la compilation, les tests JUnit et le rapport de couverture Java sont produits dans cette étape.
5. Envoyer les sources et rapports de couverture à SonarQube Cloud. L’attente du résultat de la Quality Gate est activée ; un échec fait échouer le job.
6. Téléverser les rapports de tests et de couverture comme artefact GitHub, même si une étape précédente échoue.
7. Après succès du job de validation uniquement, construire les images `front` et `back` quand le workflow est déclenché par un push sur `main` ou par un tag `v*`.

J’utilise Node 20 car la version Angular 17 du dépôt ne prend pas en charge les versions plus récentes de Node. Java 17 correspond à la cible définie dans le build Gradle. Les dépendances npm sont mises en cache à partir de `front/package-lock.json`, et Gradle à partir de ses fichiers de build et du wrapper. Les actions GitHub externes sont épinglées à des SHA complets ; Dependabot propose leurs mises à jour chaque semaine.

Les jobs de validation ne publient pas les images et ne réalisent pas de déploiement cloud. Ils produisent les contrôles CI et, sur `main` ou les tags de version, construisent les images locales de CI. Le déploiement et la publication dans un registre restent hors du périmètre actuel.

### 2.2 Scripts d’automatisation

Je n’ai pas ajouté de script shell spécifique au pipeline. Celui-ci réutilise les commandes du projet et le Gradle Wrapper :

```bash
# Dans front/
npm ci
npm test -- --watch=false --browsers=ChromeHeadlessNoSandbox --code-coverage
npm run build

# Dans back/
./gradlew --no-daemon clean build jacocoTestReport

# À la racine, après validation sur main ou un tag de version
docker build --target front --tag microcrm-front:<sha-du-commit> .
docker build --target back --tag microcrm-back:<sha-du-commit> .
```

`npm ci` reproduit l’installation du lockfile. Les options de `npm test` arrêtent Karma après une exécution, lancent Chrome en mode headless et produisent le rapport LCOV lu par SonarQube. Le build Gradle lance les tests via `build` et génère le rapport JaCoCo XML. Les chemins de sources, de classes compilées et de couverture sont regroupés dans `sonar-project.properties`.

Pour exécuter manuellement les mêmes vérifications, je me place dans les dossiers indiqués et lance les commandes ci-dessus. La construction des images s’effectue depuis la racine du dépôt, comme dans la CI.

### 2.3 Reproductibilité

On peut relancer le pipeline depuis l’onglet **Actions** de GitHub avec **Run workflow**, ou laisser GitHub le déclencher à l’ouverture ou à la mise à jour d’une pull request, après un push sur `main`, lors d’un tag `v*`, ou au rendez-vous hebdomadaire. Un échec est visible dans les journaux du job ; les rapports sont téléchargeables depuis l’artefact `test-and-coverage-reports`. Les résultats de qualité, les vulnérabilités détectées par l’analyse statique et la Quality Gate sont consultables sur le projet SonarQube Cloud.

Pour activer l’analyse SonarQube Cloud, le projet doit être importé sur la plateforme et le secret `SONAR_TOKEN` doit être enregistré dans les secrets Actions du dépôt GitHub. On ne place jamais sa valeur dans le workflow, le fichier `.properties` ni les journaux. Les clés `sonar.organization` et `sonar.projectKey` sont déclarées dans `sonar-project.properties` et doivent correspondre au projet importé.

Une pull request provenant d’un fork n’a pas accès aux secrets : l’analyse SonarQube est alors ignorée, tandis que les étapes de build et de tests continuent. Les images Docker ne sont construites que sur `main` et les tags de version, jamais sur une pull request. Les permissions du `GITHUB_TOKEN` restent limitées à la lecture du dépôt.

## 3. Plan de conteneurisation et de déploiement

### 3.1 Dockerfiles

J’ai remplacé les anciennes étapes basées sur des tags génériques (`node`, `gradle:jdk17`, `alpine:3.19`) par un Dockerfile multi-stage avec des versions explicites et des images officielles :

- `node:20-bookworm-slim` compile Angular. Node 20 reste choisi pour la compatibilité avec Angular 17 du dépôt ; cette étape de build n’est pas incluse dans l’image publiée du front. Le build npm a signalé 91 vulnérabilités dans l’arbre de dépendances, dont 6 critiques ; elles devront être triées et corrigées par des mises à jour maîtrisées, sans lancer de mise à jour majeure forcée. L’image Node utilisée est publiée dans les [Docker Official Images](https://hub.docker.com/_/node).
- `eclipse-temurin:17-jdk-alpine-3.24` compile Spring Boot avec le Gradle Wrapper du projet, qui fixe Gradle à la version 8.7.
- `eclipse-temurin:17-jre-alpine-3.24` exécute uniquement le JAR, sans embarquer le JDK ni Gradle. L’application tourne avec l’utilisateur non privilégié `10001`.
- `caddy:2.11.9-alpine` sert les fichiers Angular construits. Cette image officielle est plus légère que l’installation manuelle de Caddy dans une image Alpine générique. Caddy tourne sous l’utilisateur non privilégié `10002`.

Le multi-stage sépare les outils de compilation des images d’exécution : les sources TypeScript, `node_modules`, le JDK et Gradle ne sont pas copiés dans les images finales. Les manifests npm sont copiés avant le reste du code afin de réutiliser le cache Docker lors des changements de sources. Le `.dockerignore` existant écarte déjà les artefacts locaux.

L’image API expose le port `8080`, correspondant au port par défaut de Spring Boot. Son contrôle de santé interroge `/persons`. Le serveur Caddy écoute en HTTP sur le port interne `8080` ; Compose le publie sur le port hôte `4200` par défaut. Ce mode HTTP convient au lancement local. La terminaison TLS et les certificats relèveront de l’environnement d’hébergement.

J’ai supprimé le besoin de la cible `standalone` qui faisait tourner Caddy et Java ensemble avec Supervisor. Les deux conteneurs ont maintenant une seule responsabilité et peuvent être démarrés séparément. Les images officielles [Eclipse Temurin](https://hub.docker.com/_/eclipse-temurin) et [Caddy](https://hub.docker.com/_/caddy) sont documentées et maintenues par leurs projets respectifs.

### 3.2 docker-compose.yml

Le fichier `docker-compose.yml` orchestre deux services :

- `backend` construit la cible `back`, publie l’API sur `localhost:8081` par défaut et utilise le contrôle de santé du Dockerfile ;
- `frontend` construit la cible `front`, sert l’application sur `http://localhost:4200` et attend que l’API soit déclarée saine.

Je ne lance pas de conteneur de base de données distinct : HSQLDB est embarquée comme base en mémoire par l’application de démonstration. Les données ne sont donc pas conservées après la suppression ou le redémarrage du conteneur. Compose construit les cibles décrites dans le fichier et démarre les services avec leurs ports et leur dépendance de santé, comme décrit dans la [documentation Compose](https://docs.docker.com/compose/).

Depuis la racine du dépôt, je lance les services avec Docker Compose :

```bash
docker-compose up --build
```

L’interface est disponible à [http://localhost:4200](http://localhost:4200) et l’API à [http://localhost:8081/persons](http://localhost:8081/persons). Le port d’API du front est injecté au moment du build pour que l’adresse appelée par le navigateur corresponde au port publié par Compose. Pour libérer les conteneurs et le réseau après l’essai :

```bash
docker-compose down
```

Si l’un de ces ports est déjà utilisé, je peux choisir d’autres ports dans PowerShell sans modifier le projet :

```powershell
$env:FRONT_PORT = 4201
$env:API_PORT = 8082
docker-compose up --build
```

Le front sera alors accessible à `http://localhost:4201` et l’API à `http://localhost:8082`. Le front doit être reconstruit quand `API_PORT` change afin d’intégrer la bonne URL d’API.

Les conteneurs sont configurés avec `no-new-privileges`. Le back-end fonctionne en lecture seule et n’a accès qu’à un espace temporaire pour les fichiers runtime. Les deux services s’exécutent sous des utilisateurs non privilégiés, et les secrets ne sont pas intégrés aux images. Avant une publication ou une mise en production, je pourrai ajouter une analyse des images avec un outil comme Trivy ou Twistlock et adapter la terminaison TLS à la plateforme d’hébergement.

J’ai validé la configuration avec `docker compose config --quiet`, puis construit et démarré les services avec `docker-compose up --build --detach`. L’API est passée à l’état `healthy` et les requêtes vers l’interface et `/persons` ont toutes deux renvoyé le code HTTP 200. J’ai également vérifié que les deux images utilisent les UID non privilégiés `10001` (API) et `10002` (Caddy).
