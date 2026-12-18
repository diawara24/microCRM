<p align="center">
   <img src="./front/src/favicon.png" width="192px" />
</p>

# MicroCRM (P7 - Développeur Full-Stack - Java et Angular - Mettez en œuvre l'intégration et le déploiement continu d'une application Full-Stack)

MicroCRM est une application de démonstration basique ayant pour être objectif de servir de socle pour le module "P7 - Développeur Full-Stack".

L'application MicroCRM est une implémentation simplifiée d'un ["CRM" (Customer Relationship Management)](https://fr.wikipedia.org/wiki/Gestion_de_la_relation_client). Les fonctionnalités sont limitées à la création, édition et la visualisations des individus liés à des organisations.

![Page d'accueil](./misc/screenshots/screenshot_1.png)
![Édition de la fiche d'un individu](./misc/screenshots/screenshot_2.png)

## Code source

### Organisation

Ce [monorepo](https://en.wikipedia.org/wiki/Monorepo) contient les 2 composantes du projet "MicroCRM":

- La partie serveur (ou "backend"), en Java SpringBoot 3;
- La partie cliente (ou "frontend"), en Angular 17.

### Démarrer avec les sources

#### Serveur

##### Dépendances

- [OpenJDK >= 17](https://openjdk.org/)

##### Procédure

1. Se positionner dans le répertoire `back` avec une invite de commande:

   ```shell
   cd back
   ```

2. Construire le JAR:

   ```shell
   # Sur Linux
   ./gradlew build

   # Sur Windows
   gradlew.bat build
   ```

3. Démarrer le service:

   ```shell
   java -jar build/libs/microcrm-0.0.1-SNAPSHOT.jar
   ```

Puis ouvrir l'URL http://localhost:8080 dans votre navigateur.

#### Client

##### Dépendances

- [NPM >= 10.2.4](https://www.npmjs.com/)

##### Procédure

1. Se positionner dans le répertoire `front` avec une invite de commande:

   ```shell
   cd front
   ```

2. (La première fois seulement) Installer les dépendances NodeJS:

   ```shell
   npm install
   ```

3. Démarrer le service de développement:

   ```shell
   npx @angular/cli serve
   ```

Puis ouvrir l'URL http://localhost:4200 dans votre navigateur.

### Exécution des tests

#### Client

**Dépendances**

- Google Chrome ou Chromium

Dans votre terminal:

```shell
cd front
CHROME_BIN=</path/to/google/chrome> npm test
```

#### Serveur

Dans votre terminal:

```shell
cd back
./gradlew test
```

### Lancer avec Docker Compose

Les images front et back sont publiées sur Docker Hub après validation du workflow GitHub Actions. Pour tester les dernières images publiées, définissez votre identifiant Docker Hub puis, depuis la racine du dépôt, démarrez les services :

```powershell
$env:DOCKERHUB_USERNAME = "votre-compte-dockerhub"
docker compose up -d
```

Sur Linux ou macOS, vous pouvez définir la variable pour la commande :

```shell
DOCKERHUB_USERNAME=votre-compte-dockerhub docker compose up -d
```

Le front-end est disponible sur http://localhost:4200 et l'API sur http://localhost:8081/persons. Pour arrêter les services :

```shell
docker compose down
```

Compose récupère les images `latest` sur Docker Hub à chaque démarrage. Les dépôts étant publics, `docker login` n'est pas nécessaire pour les télécharger ; il sert à publier des images depuis votre poste. Le front publié appelle l'API sur `localhost:8081` dans le navigateur. Si `API_PORT` est changé, le front continuera d'utiliser le port `8081`.

### Logs avec la stack ELK locale

Le back-end écrit des logs JSON sur la console avec les champs `@timestamp`, `level`, `logger_name` et `message`. Il émet aussi une ligne par requête avec `http_status` et `duration_ms`. Caddy écrit les accès HTTP du front en JSON, notamment le code HTTP et la durée de la requête. Docker transmet les sorties des deux conteneurs à Logstash via GELF ; Logstash conserve les données JSON analysées sous le champ `app` dans l’index journalier `docker-logs-*`.

Pour reconstruire les changements du dépôt et démarrer les services localement sans télécharger les images Docker Hub :

```powershell
$env:DOCKERHUB_USERNAME = "diawara24"
docker compose up -d --build --pull never --force-recreate
```

La stack ELK doit déjà tourner depuis `D:\Openclassroom\Stack ELK`. Ouvrez ensuite Kibana sur [http://localhost:5601](http://localhost:5601). Dans **Stack Management → Data Views**, créez la Data View `docker-logs-*` avec le champ temporel `@timestamp`. Dans **Discover**, les événements seront filtrables par le champ `tag`, avec les valeurs `p7-microcrm-back` et `p7-microcrm-front`.

Dans **Analytics → Visualize Library**, les graphiques de départ peuvent être construits avec Lens :

- **Volume des logs** : métrique Count, axe horizontal `@timestamp` en intervalles temporels.
- **Erreurs** : filtre KQL `app.level : ERROR or app.level : error or app.http_status >= 500`, puis Count par intervalle temporel ou par `tag`.
- **Niveaux** : Count avec `app.level` comme catégories et `tag` comme série.
- **Durée des requêtes back** : percentile 95 du champ `app.duration_ms`, filtré sur `tag : "p7-microcrm-back"`.
- **Durée des requêtes front** : percentile 95 du champ `app.duration`, filtré sur `tag : "p7-microcrm-front"` ; Caddy exprime cette durée en secondes.

Enregistre les visualisations, puis ajoute-les à un dashboard nommé **MicroCRM — logs et requêtes**. Le pilote GELF ne collecte pas les erreurs JavaScript qui restent dans la console du navigateur ; cette remontée demanderait une instrumentation côté Angular.
