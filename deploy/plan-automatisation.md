# Plan d’automatisation CI/CD

## Contexte et objectifs

Ce document constitue le cadrage préalable à la configuration des pipelines. Il décrit quand lancer les contrôles, ce qu’ils doivent vérifier et les principes retenus pour construire et déployer l’application.

Le dépôt est un monorepo composé d’un front-end Angular (`front/`) et d’un back-end Spring Boot/Gradle (`back/`). Les tests Angular sont exécutés avec Jasmine et Karma. Les tests Java utilisent JUnit et Spring Boot, avec des tests de contexte et un test d’intégration de repository. Les commandes de référence sont `npm ci`, `npm test` et `npm run build` côté front, puis `./gradlew test` et `./gradlew build` côté back.

Les objectifs de l’automatisation sont de détecter les régressions avant la fusion, maintenir un niveau de qualité vérifiable et produire des images conteneurisées traçables. Les contrôles doivent rester adaptés à la taille actuelle de l’application et pouvoir évoluer avec elle.

## Plan de testing périodique

### Types de tests

**Front-end Angular**

- Les tests unitaires des composants et services existants sont exécutés par Jasmine/Karma en mode headless dans la CI.
- Le build Angular de production est vérifié afin de détecter les erreurs de compilation et de vérifier les budgets de bundle définis dans `angular.json`.
- Lorsque des parcours complets seront ajoutés, des tests end-to-end couvriront les usages essentiels, notamment l’affichage et la modification des personnes et organisations. Ils ne sont pas encore configurés dans le dépôt et ne sont donc pas un prérequis du premier pipeline.

**Back-end Spring Boot**

- Les tests unitaires et tests de contexte existants sont exécutés avec JUnit via Gradle.
- Les tests d’intégration vérifient les interactions avec Spring Data/JPA et la base HSQLDB de test.
- Le build Gradle vérifie la compilation et l’assemblage du JAR en plus des tests.

### Déclencheurs et fréquence

| Événement | Contrôles | Objectif |
|---|---|---|
| Pull request vers la branche principale | Tests Angular, build Angular de production, tests Gradle et build du back-end | Bloquer la fusion en cas de régression ou d’échec de compilation ; donner un retour rapide sur les changements proposés. |
| Push sur la branche principale | Même suite complète que sur les pull requests | Confirmer l’état intégré de la branche et conserver une base vérifiée pour la livraison. |
| Exécution planifiée, au moins une fois par semaine | Suite complète, analyse SonarQube Cloud et vérification des dépendances et images de base | Détecter les problèmes qui apparaissent avec le temps, notamment les vulnérabilités publiées après la dernière modification du code. |
| Création d’une version ou d’un tag de livraison | Suite complète et construction des images Docker destinées à la publication | Ne publier que des artefacts construits à partir d’un commit vérifié et identifiable. |

Dans la première version du pipeline, la suite complète reste exécutée pour chaque pull request et chaque push sur la branche principale. Le dépôt étant de taille modeste, ce choix est plus simple et plus sûr que de maintenir une sélection de tests selon les chemins modifiés. Les jobs front-end et back-end peuvent s’exécuter en parallèle.

Les tests end-to-end et les tests de fumée après déploiement seront ajoutés quand un environnement de recette sera disponible. Ils compléteront les tests unitaires et d’intégration, sans les remplacer.

## Plan de sécurité

### SonarQube Cloud

SonarQube Cloud apporte une analyse statique du code et un suivi de la qualité. L’analyse est lancée sur les pull requests pour donner une visibilité avant fusion, puis sur la branche principale pour suivre l’évolution du projet. La Quality Gate sert de règle de décision : une pull request ne doit pas être fusionnée si elle échoue aux critères définis pour le nouveau code.

L’analyse doit surveiller notamment :

- les vulnérabilités et points faibles de sécurité détectés par l’analyse statique ;
- les bugs potentiels et erreurs susceptibles de produire un comportement incorrect ;
- les code smells, duplications et problèmes de maintenabilité ;
- la couverture des tests sur le nouveau code, lorsque les rapports de couverture sont générés et transmis à SonarQube.

SonarQube complète les tests et la revue de code. Il ne prouve pas l’absence de vulnérabilité et ne remplace ni les tests d’exécution ni la mise à jour des dépendances. Les critères de couverture et les seuils de la Quality Gate devront être définis à partir d’une mesure initiale du dépôt plutôt qu’imposés sans référence.

### Secrets, permissions et dépendances

- Aucun secret, mot de passe, jeton ou fichier de configuration sensible ne doit être commité ni imprimé dans les journaux CI.
- Les secrets nécessaires à l’analyse SonarQube ou à une publication d’image sont stockés dans les secrets GitHub, avec une portée minimale. Les secrets de déploiement sont réservés aux environnements concernés.
- Les workflows déclenchés par une pull request externe ne reçoivent pas de secrets de publication ou de déploiement. Les permissions du `GITHUB_TOKEN` sont limitées au minimum requis pour chaque job.
- Les actions GitHub externes sont épinglées à un SHA complet et mises à jour régulièrement.
- Les dépendances JavaScript restent installées à partir de `package-lock.json` avec `npm ci`. Les versions Gradle sont pilotées par le wrapper du dépôt. Les manifests et lockfiles sont revus et mis à jour régulièrement.
- Dependabot est prévu pour proposer les mises à jour de dépendances npm, Gradle, images Docker et GitHub Actions. Les alertes de sécurité doivent être traitées en priorité, puis vérifiées par les tests avant fusion.
- Les images de base sont maintenues sur des versions explicites et mises à jour de façon contrôlée. Les images publiées sont associées au commit source et à un tag de version ; le digest permet d’identifier exactement le contenu déployé.

## Principes de conteneurisation et de déploiement

### Rôle des Dockerfiles existants

Lors du cadrage initial, le `Dockerfile` à la racine contenait des étapes multi-stage et trois cibles : `front`, `back` et `standalone`. Cette cible regroupait Caddy et Spring Boot dans un conteneur commun. La mise en œuvre décrite dans [la documentation technique](documentation-technique.md) conserve les deux services séparés dans Compose et remplace la cible standalone. Le `.dockerignore` exclut certains artefacts locaux tels que `node_modules`, `dist` et `back/build`.

La CI valide les applications en dehors de Docker, puis construit les images à partir du commit validé. Elle ne publie pas d’image depuis une pull request. La construction de conteneurs doit réutiliser les sorties de build lorsque cela est possible, limiter le contenu de l’image finale et employer des versions de base explicites. Les décalages de versions Java et le port exposé par la cible `back` seront harmonisés avant de considérer ces images comme prêtes pour la production.

La cible `standalone` est conservée pour faciliter la démonstration et l’exercice. Pour un déploiement durable, je privilégie deux conteneurs distincts : le front servi par Caddy et l’API Spring Boot. Cette séparation permet de déployer, redémarrer et faire évoluer chaque composant indépendamment.

### Rôle de docker-compose

Lors du cadrage initial, aucun fichier `docker-compose.yml` n’était présent. La configuration Compose a depuis été ajoutée pour démarrer le front et le back ; ses services, ports et commandes sont décrits dans [la documentation technique](documentation-technique.md). La base HSQLDB reste embarquée dans l’application de démonstration.

Compose sert à orchestrer les services d’un environnement ; il ne remplace ni les builds CI, ni le registre d’images, ni la plateforme de déploiement. Les secrets de production ne sont pas inscrits en clair dans le fichier Compose. Les paramètres locaux sont fournis par un fichier d’environnement non versionné ou par le mécanisme de secrets de la plateforme.

### Stratégie de publication et de déploiement

1. Après succès des contrôles sur la branche principale, construire les images front et back une seule fois.
2. Publier les images dans un registre (par exemple GitHub Container Registry), avec un tag immuable lié au commit et, pour une livraison, un tag de version. Le tag `latest` ne doit pas être la référence utilisée pour garantir la reproductibilité d’un déploiement.
3. Déployer automatiquement en recette l’image issue de la branche principale lorsque cet environnement sera disponible. Lancer ensuite des tests de fumée pour vérifier que l’application et ses endpoints répondent.
4. Promouvoir en production les mêmes images déjà vérifiées en recette, sans les reconstruire. Le déploiement de production est déclenché par une version validée et protégé par un environnement GitHub avec approbation si le contexte le demande.
5. Conserver le digest et le commit de chaque livraison afin de pouvoir identifier la version en cours et revenir à la dernière version stable en cas d’incident.

La publication sur Docker Hub est activée dans `.github/workflows/ci.yml` après succès des contrôles, pour les push sur `main` et les tags `v*`. Les secrets Actions `DOCKERHUB_USERNAME` et `DOCKERHUB_TOKEN` doivent être configurés ; les images sont publiées avec le SHA du commit et un tag `latest` (branche `main`) ou le nom du tag de version. Le déploiement automatique sur un hébergeur reste à définir. Pour l’essai gratuit, `docker-compose.yml` récupère les images publiques et les lance localement.

## Mise en œuvre de la CI

Le workflow `.github/workflows/ci.yml` applique ces règles sur les pull requests vers `main`, les push sur `main`, les tags `v*` et une exécution hebdomadaire. Il lance les tests et builds des deux applications, transmet les rapports de couverture à SonarQube Cloud et publie sur Docker Hub les images front/back après validation d’un push sur `main` ou d’un tag. Il ne déploie pas l’application sur un hébergeur.

Pour activer l’analyse SonarQube Cloud, le dépôt doit être importé dans l’organisation SonarQube Cloud correspondante et le secret GitHub `SONAR_TOKEN` doit être créé. Les valeurs `sonar.organization` et `sonar.projectKey` dans `sonar-project.properties` doivent correspondre aux identifiants affichés par ce projet. L’analyse sur une pull request issue d’un fork est ignorée, car les secrets GitHub ne sont pas transmis à ces exécutions.

## Critères de réussite

- Une pull request ne peut pas être fusionnée si les tests front ou back, les builds ou la Quality Gate échouent.
- Chaque commit intégré à la branche principale dispose d’un résultat CI consultable.
- Chaque image livrée peut être reliée à un commit et à une version source précis.
- Les secrets ne sont pas exposés aux builds non fiables et les dépendances font l’objet d’un suivi régulier.
- Les déploiements utilisent les images vérifiées et disposent d’une procédure de retour à la version stable précédente.
