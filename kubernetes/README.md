Basis sur Kubernetes — guide d'apprentissage
Chart Helm multi-environnements (dev / staging / prod) + CI/CD GitHub Actions + monitoring, pour le projet
`SaeedAbb/basic-project` (Angular + Spring Boot + Keycloak + PostgreSQL).
> **Ce qui a été testé** : `helm lint`, `helm template` et validation des schémas (`kubeconform`, K8s 1.30)
> sur les 3 environnements, cohérence interne du rendu (clés de Secret, selectors, ports, QoS, realm patché),
> et application du patch sur une copie propre du dépôt.
> **Ce qui n'a PAS été testé** : le démarrage réel sur un cluster et les builds Docker (pas de cluster ni de Docker
> dans mon environnement). Les erreurs de démarrage éventuelles sont donc à traiter avec la section *Dépannage*, c'est aussi de l'apprentissage.
---
0. Contenu
```
kubernetes/
├── README.md                          ← ce guide
├── Makefile                           ← raccourcis : make template / up / status / rollback
├── app-changes/basis-k8s-app-changes.patch   ← corrections du code à appliquer AVANT (section 1)
├── helm/basis/
│   ├── Chart.yaml  values.yaml  values-dev.yaml  values-staging.yaml  values-prod.yaml  ci-values.yaml
│   ├── files/realm-export.json        ← ton realm Keycloak (patché par Helm selon l'environnement)
│   └── templates/
│       ├── _helpers.tpl  _postgres.tpl        ← "fonctions" Helm réutilisables
│       ├── namespace.yaml  serviceaccount.yaml
│       ├── configmap.yaml  configmap-frontend-env.yaml  configmap-keycloak-realm.yaml  secret.yaml
│       ├── postgres.yaml  keycloak-postgres.yaml      ← StatefulSet + PVC
│       ├── keycloak.yaml  backend.yaml  frontend.yaml  mailhog.yaml
│       ├── ingress.yaml  hpa.yaml  pdb.yaml  networkpolicy.yaml  monitoring.yaml
├── monitoring/kube-prometheus-stack-values.yaml
└── cluster-addons/clusterissuer-letsencrypt.yaml  ← HTTPS en prod (cert-manager)
.github/workflows/
├── k8s-validate.yml                   ← lint + render + kubeconform à chaque PR
└── cd-k8s.yml                         ← build des images + déploiement Helm (dev → staging → prod)
```
Copie `kubernetes/` et `.github/workflows/*` à la racine de ton dépôt.
---
1. ⚠️ Problèmes trouvés dans ton dépôt (à corriger avant de déployer)
   Je les ai trouvés en lisant le code. Le patch `app-changes/basis-k8s-app-changes.patch` corrige les points 1 à 4 :
   `git apply kubernetes/app-changes/basis-k8s-app-changes.patch`
#	Problème	Pourquoi c'est bloquant	Correction
1	Le front lit `environment.ts` (compilé), jamais `window.env`	`env.js` / `envsubst` / variables `API_URL`... sont ignorés : l'appli appelle toujours `localhost:8080` et `localhost:8180`, même dans ton docker-compose	`environment.ts` lit maintenant `window.env` (avec valeurs localhost par défaut, donc `ng serve` ne change pas). Dans K8s `env.js` est fourni par une ConfigMap
2	`frontend/Dockerfile.prod` : `COPY nginx.conf` mais ce fichier n'existe pas ; `npm ci --only=production` n'installe pas `@angular/cli` (devDependency) ; `envsubst` ne comprend pas la syntaxe `${VAR:-défaut}` ; tourne en root	Le build échoue / config cassée	Nouveau `Dockerfile.prod` (nginx non-root, port 8080) + `nginx.conf` (SPA fallback, cache, `/healthz`). À vérifier : le builder Angular `application` écrit dans `dist/basis-frontend/browser` (ton `Dockerfile` actuel copie `dist/basis-frontend`)
3	`SecurityConfig` n'autorise que `/actuator/health`	Les probes `/actuator/health/liveness` et `/readiness` répondent 401 → pods jamais Ready	`permitAll` sur `/actuator/health/**` et `/actuator/prometheus`
4	Pas de `micrometer-registry-prometheus` dans le `pom.xml`	`/actuator/prometheus` répond 404 même s'il est « exposé »	Dépendance ajoutée (version gérée par Spring Boot)
5	`application-docker.yml` fige `issuer-uri: http://keycloak:8080/...` et écrit des logs dans `/app/logs`	Le token est émis avec l'URL publique de Keycloak (`iss`), Spring compare avec l'issuer configuré → 401	On n'utilise pas le profil `docker` dans K8s. Le chart passe l'issuer public + les clés JWKS par l'URL interne (variables déjà prévues dans `application.yml`)
6	`JAVA_OPTS` n'est jamais lu (`ENTRYPOINT ["java","-jar","app.jar"]`)	Les limites mémoire de la JVM ne sont pas appliquées	Le chart utilise `JAVA_TOOL_OPTIONS` (lu nativement par la JVM) avec `MaxRAMPercentage`
7	Le realm référence `loginTheme: basis-theme` mais les thèmes ne sont pas montés dans K8s	Keycloak retombe sur le thème par défaut (fonctionnel, juste moins joli)	Plus tard : image Keycloak personnalisée (`FROM quay.io/keycloak/keycloak:23.0` + `COPY docker/keycloak/themes /opt/keycloak/themes`)
8	`ci.yml` (job `build-images`) construit le front avec `Dockerfile` (`serve`, root) et d'autres tags	Doublon avec `cd-k8s.yml`	Supprime le job `build-images` de `ci.yml`, garde les tests
---
2. Démarrer en local (Minikube, environnement dev)
```bash
# 1. Cluster (6 Go de RAM conseillés ; --cni=calico seulement si tu veux tester les NetworkPolicy)
minikube start --cpus=4 --memory=6144
minikube addons enable ingress          # nginx Ingress Controller
minikube addons enable metrics-server   # nécessaire au HPA

# 2. Construire les images DANS le Docker de Minikube (pas besoin de registry)
eval $(minikube docker-env)             # PowerShell : minikube docker-env --shell powershell | Invoke-Expression
docker build -t ghcr.io/saeedabb/basic-project/backend:local  -f backend/Dockerfile .
docker build -t ghcr.io/saeedabb/basic-project/frontend:local -f frontend/Dockerfile.prod frontend

# 3. Déployer
cd kubernetes
make template ENV=dev                   # lis le YAML généré AVANT de déployer
make up ENV=dev TAG=local
kubectl -n basis-dev get pods -w
```
Accès : ajoute dans ton fichier hosts (Windows : `C:\Windows\System32\drivers\etc\hosts`, en administrateur) :
```
127.0.0.1  app.dev.basis.local auth.dev.basis.local      # + lance `minikube tunnel` (driver docker)
# ou, avec le driver VM :  <résultat de `minikube ip`>  app.dev.basis.local auth.dev.basis.local
```
Application : http://app.dev.basis.local (utilisateurs du realm : `admin@basis.com` / `admin123`, `user@basis.com`)
Keycloak admin : http://auth.dev.basis.local (`admin` / `dev-kc-admin`, défini dans `values-dev.yaml`)
Mailhog : `kubectl -n basis-dev port-forward svc/mailhog 8025:8025`
Swagger (dev seulement) : http://app.dev.basis.local/swagger-ui.html
Ordre de démarrage attendu : `postgres-0` et `keycloak-postgres-0` → init-containers « wait-for-db » → Keycloak (1-3 min) → backend (30-90 s, Flyway).
---
3. Parcours d'apprentissage (notion → fichier → exercice)
   3.1 docker-compose → Kubernetes
   docker-compose	Kubernetes	Fichier
   `services.postgres` + volume	StatefulSet + Service headless + PVC	`_postgres.tpl`, `postgres.yaml`
   `keycloak-postgres`	idem (même template, autres valeurs)	`keycloak-postgres.yaml`
   `keycloak`	Deployment + Service	`keycloak.yaml`
   `backend`, `frontend`	Deployment + Service	`backend.yaml`, `frontend.yaml`
   `environment:` / `.env`	ConfigMap (public) + Secret (sensible)	`configmap.yaml`, `secret.yaml`
   `ports: "80:80"`	Ingress	`ingress.yaml`
   `depends_on: service_healthy`	initContainer + readinessProbe	`backend.yaml`, `keycloak.yaml`
   `healthcheck`	startup / liveness / readiness probes	idem
   `mailhog`	Deployment (dev uniquement)	`mailhog.yaml`
   `networks`	Services + DNS interne + NetworkPolicy	`networkpolicy.yaml`
   3.2 Lire Helm (cheat-sheet)
   Syntaxe	Signification
   `{{ .Values.backend.replicas }}`	valeur lue dans les fichiers `values*.yaml`
   `{{ .Release.Namespace }}`	namespace de l'installation (`-n basis-dev`)
   `{{ ... | quote }}`	entoure de guillemets (indispensable pour les chaînes dans une ConfigMap)
   `{{- ... }}`	le `-` supprime les espaces/sauts de ligne avant (et `-}}` après)
   `{{ include "basis.labels" . | nindent 4 }}`	appelle un template nommé et l'indente de 4 espaces
   `{{- toYaml .Values.x | nindent 12 }}`	convertit une map en YAML (ex: `resources`)
   `{{- if ... }}...{{- end }}` / `{{- with ... }}` / `{{- range ... }}`	condition / changement de contexte / boucle
   `required "msg" .Values.x`	fait échouer le déploiement si la valeur est vide
   `sha256sum` (annotations `checksum/...`)	hash du contenu : si la ConfigMap change, les pods redémarrent
   Exercice : `make template ENV=prod > /tmp/prod.yaml` puis compare avec `make template ENV=dev`. Cherche : replicas, HPA, `tls:`, `NetworkPolicy`, `qosClass`.
   3.3 Configuration : `.env` → ConfigMap / Secret
   Backend : `envFrom: configMapRef` (toutes les clés de `basis-config` deviennent des variables) + `secretKeyRef` clé par clé pour les mots de passe.
   Front : `env.js` généré par Helm (`configmap-frontend-env.yaml`), monté par-dessus `assets/env.js` avec `subPath`. Une seule image pour tous les environnements.
   Le point critique Keycloak : issuer = URL publique (`https://auth...`), JWKS = URL interne (`http://keycloak:8080`).
   Exercices :
```bash
kubectl -n basis-dev exec deploy/backend -- env | grep -E 'DB_|KEYCLOAK_|CORS_'
kubectl -n basis-dev get secret basis-secrets -o jsonpath='{.data.DB_PASSWORD}' | base64 -d     # base64 ≠ chiffrement !
# Change une valeur dans values-dev.yaml (ex: backend.javaToolOptions) puis `make up` :
# observe que les pods sont recréés tout seuls (annotation checksum/config).
```
3.4 Stockage : StatefulSet, PV, PVC
```bash
kubectl -n basis-dev get statefulset,pvc,pv
kubectl -n basis-dev exec -it postgres-0 -- psql -U basis_user -d basis_db -c "select count(*) from basis.users;"
```
`kubectl -n basis-dev delete pod postgres-0` → le pod revient avec le même nom et le même disque.
`make down ENV=dev` puis `make up ENV=dev TAG=local` → les PVC ont survécu, les données aussi.
`make purge ENV=dev` supprime aussi les PVC (données perdues). Compare avec un Deployment qui n'aurait pas de PVC.
⚠️ Piège classique : change `dbPassword` dans le Secret après le premier démarrage → le backend échoue (`password authentication failed`), car Postgres ne lit `POSTGRES_PASSWORD` qu'à l'initialisation du disque.
3.5 Probes (startup / liveness / readiness)
startup : laisse du temps au démarrage (Flyway). liveness : « bloqué ? » → redémarre. readiness : « prêt ? » → retiré du Service sans redémarrer.
Règle d'or : la liveness ne doit pas dépendre de la base (sinon une panne de DB fait redémarrer tout le monde en boucle).
```bash
kubectl -n basis-dev scale statefulset/postgres --replicas=0   # coupe la base
kubectl -n basis-dev get pods -w                               # le backend reste Running ET Ready : pas de redémarrage en boucle (c'est voulu)
kubectl -n basis-dev exec deploy/backend -- curl -s localhost:8080/actuator/health/liveness    # {"status":"UP"}
kubectl -n basis-dev exec deploy/backend -- curl -s localhost:8080/actuator/health             # DOWN (détail de la base)
kubectl -n basis-dev scale statefulset/postgres --replicas=1
```
Par défaut, les groupes `liveness`/`readiness` de Spring Boot ne contiennent pas la base de données. Si tu veux que la
readiness en dépende (le pod sort du Service quand la DB tombe), ajoute dans `application.yml` :
`management.endpoint.health.group.readiness.include: readinessState,db`. À toi de choisir (et de mesurer les conséquences).
3.6 Requests, limits, QoS
Environnement	Backend	Postgres	QoS
dev / staging	requests < limits	requests < limits	Burstable
prod	requests = limits	requests = limits	Guaranteed (dernier évincé si le nœud manque de ressources)
(aucune ressource définie)	—	—	BestEffort (premier évincé)
`requests` : garanti, utilisé par le scheduler et par l'HPA (le % CPU est relatif au request).
`limits` : plafond. Mémoire dépassée → OOMKilled. CPU dépassé → ralenti (throttling).
```bash
kubectl -n basis-prod get pod -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass
# Provoquer un OOMKill (dev) :
kubectl -n basis-dev set resources deploy/backend --limits=memory=300Mi
kubectl -n basis-dev describe pod -l app.kubernetes.io/component=backend | grep -A3 "Last State"
make up ENV=dev TAG=local        # Helm remet les valeurs du chart (notion de "drift")
```
3.7 HPA (autoscaling horizontal)
Activé en staging et prod. Prérequis : `metrics-server`.
```bash
make up ENV=staging TAG=local
kubectl -n basis-staging get hpa -w
# Dans un autre terminal, génère de la charge :
kubectl -n basis-staging run load --rm -it --image=busybox:1.36 --restart=Never -- \
  /bin/sh -c 'while true; do wget -q -O- http://frontend:8080/ >/dev/null; done'
```
Observe `TARGETS` (ex: `180%/70%`) et `REPLICAS` qui monte, puis redescend ~5 min après l'arrêt de la charge (`stabilizationWindowSeconds: 300`).
3.8 Ingress
Deux Ingress : `basis-app` (`/api` → backend, `/` → frontend, même hôte donc pas de CORS) et `basis-auth` (Keycloak, avec `proxy-buffer-size` pour éviter les 502).
```bash
kubectl -n basis-dev describe ingress basis-app
curl -i http://app.dev.basis.local/api/v1/users       # 401 attendu (pas de token) : la route fonctionne
curl -i http://app.dev.basis.local/actuator/health    # tombe sur le FRONT (/actuator n'est pas routé vers le backend, volontaire)
```
3.9 Helm multi-environnements
`helm upgrade --install basis ... -f values.yaml -f values-dev.yaml` : le dernier fichier gagne, clé par clé.
dev	staging	prod
Namespace	`basis-dev`	`basis-staging`	`basis-prod`
Spring profile	default (swagger, DEBUG)	prod	prod
Keycloak	`start-dev`, users de démo, mailhog	`start`	`start`, sans users, `sslRequired: external`
Réplicas	1	HPA 1→3	HPA 2→6 + PDB
TLS	non	non	oui (cert-manager)
NetworkPolicy	non	non	oui
Monitoring	non	oui	oui
```bash
helm -n basis-dev list
helm -n basis-dev history basis
helm -n basis-dev get values basis                    # valeurs utilisées
helm -n basis-dev get manifest basis | less           # YAML réellement installé
make rollback ENV=dev                                 # revient à la révision précédente
```
> Les `values-*.yaml` ne contiennent jamais de vrais secrets : en dev ce sont des valeurs bidon, en staging/prod la CI les injecte.
3.10 CI/CD avec GitHub Actions
```
PR touchant kubernetes/  ──► k8s-validate.yml : helm lint + helm template + kubeconform (3 envs en parallèle)

push develop ──► cd-k8s.yml : build backend+frontend ──► ghcr.io (tag sha-1a2b3c4) ──► helm upgrade ──► DEV
push master  ──► cd-k8s.yml : build ──► ghcr.io ──► helm upgrade ──► STAGING
manuel (workflow_dispatch, environment=prod, image_tag=sha-1a2b3c4)
             ──► (validation humaine) ──► helm upgrade avec le MÊME tag déjà testé ──► PROD
```
Configuration GitHub (Settings → Environments → créer `dev`, `staging`, `prod`) :
Secret (par environnement)	Contenu
`KUBE_CONFIG_B64`	kubeconfig encodé : `base64 -w0 ~/.kube/config` (macOS : `base64 -i`; PowerShell : `[Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\.kube\config"))`)
`DB_USERNAME`, `DB_PASSWORD`	base de l'appli
`KEYCLOAK_DB_USERNAME`, `KEYCLOAK_DB_PASSWORD`	base de Keycloak
`KEYCLOAK_ADMIN_USERNAME`, `KEYCLOAK_ADMIN_PASSWORD`	admin Keycloak (utilisé aussi par le backend)
`GHCR_PULL_TOKEN` (optionnel)	PAT `read:packages` si tes images ghcr sont privées
Sur `prod`, active Required reviewers : le job attend ton approbation avant de démarrer.
Le cluster doit être joignable depuis GitHub. VPS (k3s) : oui, via l'IP publique dans le kubeconfig (idéalement un ServiceAccount limité au namespace, pas l'admin). Minikube local : non → installe un self-hosted runner sur ta machine (Settings → Actions → Runners) et mets `runs-on: self-hosted` sur le job `deploy`.
Images privées sans `GHCR_PULL_TOKEN` : rends les packages publics pour apprendre (Package settings → Change visibility).
Retour arrière : `helm rollback basis <révision> -n basis-prod` ; `--atomic` le fait déjà automatiquement si le déploiement échoue.
3.11 Monitoring (Prometheus + Grafana)
```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts && helm repo update
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace -f kubernetes/monitoring/kube-prometheus-stack-values.yaml

# Installe d'abord la stack : le chart basis crée un ServiceMonitor (CRD fournie par cette stack).
cd kubernetes
make up ENV=dev TAG=local EXTRA="--set monitoring.serviceMonitor.enabled=true --set monitoring.prometheusRule.enabled=true"

kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090   # Status → Targets : "backend" doit être UP
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80                         # admin / change-me-local-only
```
Grafana → Dashboards → Import → ID 4701 (« JVM (Micrometer) »). Le label `application="basis-backend"` vient de `management.metrics.tags` dans ton `application.yml`.
Requêtes à essayer : `http_server_requests_seconds_count`, `jvm_memory_used_bytes{area="heap"}`, `hikaricp_connections_active`.
Alerte : `kubectl -n basis-dev scale deploy/backend --replicas=0` → après 2 min `BasisBackendDown` passe en firing (Prometheus → Alerts).
3.12 Passer en prod (VPS k3s ou autre)
Ingress controller : k3s embarque Traefik ; soit tu installes ingress-nginx (`className: nginx`), soit tu changes `ingress.className` dans `values-prod.yaml`.
DNS : `app.<ton-domaine>` et `auth.<ton-domaine>` → IP du serveur. Remplace `example.com` dans `values-prod.yaml`.
cert-manager + `cluster-addons/clusterissuer-letsencrypt.yaml` (commandes dans le fichier).
NetworkPolicy : k3s applique les NetworkPolicy nativement (kube-router).
Secrets de prod dans GitHub Environment `prod`, puis workflow manuel avec le tag testé en staging.
---
4. Dépannage
   Symptôme	Cause probable	Commande / solution
   `ImagePullBackOff`	image introuvable ou privée	`kubectl -n NS describe pod X` ; en local, build dans `minikube docker-env` avec le tag `local` ; sinon package ghcr public ou `GHCR_PULL_TOKEN`
   Backend `Running` mais jamais `Ready` (probe 401)	patch `SecurityConfig` non appliqué	appliquer le patch, ou temporairement `make up ENV=dev TAG=local EXTRA="--set backend.probes.livenessPath=/actuator/health --set backend.probes.readinessPath=/actuator/health"`
   Backend `CrashLoopBackOff`	DB injoignable, Flyway, mauvais mot de passe	`kubectl -n NS logs deploy/backend --previous`
   API répond 401 avec un token valide	issuer ≠ claim `iss`	décode le token sur jwt.io : `iss` doit être exactement `KEYCLOAK_ISSUER_URI` (`kubectl exec deploy/backend -- env | grep ISSUER`)
   Keycloak : « Invalid parameter: redirect_uri »	l'URL du front ne correspond pas au realm importé	le realm est importé une seule fois (si le realm existe déjà, l'import est ignoré). `make purge` ou corrige dans la console Keycloak
   502 Bad Gateway sur Keycloak	gros cookies	annotation `proxy-buffer-size` déjà présente ; vérifie que l'Ingress `basis-auth` est bien celui utilisé
   PVC `Pending`	pas de StorageClass par défaut	`kubectl get storageclass` ; Minikube : addon `storage-provisioner`
   HPA `TARGETS: <unknown>`	metrics-server absent ou pas encore prêt	`minikube addons enable metrics-server`, attendre 1-2 min
   Le front appelle `localhost`	patch `environment.ts` non appliqué / image ancienne	vérifie `curl http://app.dev.basis.local/assets/env.js` : il doit contenir tes URLs
   `no matches for kind "ServiceMonitor"`	stack Prometheus pas installée	installe `kube-prometheus-stack` d'abord (3.11)
   Pod `Pending` « Insufficient memory/cpu »	cluster trop petit	`minikube start --memory=8192` ou réduis `resources.requests`
   Commandes de base à connaître par cœur : `kubectl get`, `describe`, `logs [-f] [--previous]`, `exec -it`, `port-forward`, `rollout status|undo|restart`, `top pods`, `get events --sort-by=.lastTimestamp`.
---
5. Bonnes pratiques appliquées (et ce qui reste à apprendre)
   Déjà dans le chart : un namespace par environnement · labels standards · requests/limits partout · probes startup/liveness/readiness · `RollingUpdate` sans coupure · conteneurs non-root, rootfs en lecture seule, `capabilities: drop ALL`, `seccomp RuntimeDefault` (sauf Postgres, dont l'entrypoint a besoin de root pour initialiser le disque) · pas de token ServiceAccount monté · `required` sur les secrets · rollout automatique au changement de config · PDB et répartition par nœud · NetworkPolicy deny-by-default · une image par composant, construite une seule fois et promue de staging à prod · `--atomic` + `concurrency` dans la CD · images taguées par SHA (jamais `latest` en déploiement).
   Étapes suivantes (dans cet ordre conseillé) :
   Sealed Secrets ou External Secrets : aujourd'hui les secrets transitent par les `values` Helm (stockées dans le Secret de release, lisible par qui lit les secrets du namespace).
   Sauvegardes Postgres : un `CronJob` `pg_dump` vers un stockage externe, et un test de restauration.
   ResourceQuota + LimitRange par namespace.
   Image Keycloak personnalisée (thèmes), puis `KC_PROXY_HEADERS` si tu montes de version.
   Restreindre `/admin` de Keycloak (Ingress dédié + liste d'IP autorisées).
   Scan d'images (Trivy sur les images buildées) et signature (cosign).
   GitOps avec Argo CD (le dépôt devient la source de vérité, la CD « pousse » → le cluster « tire »).