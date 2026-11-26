{{/*
Template réutilisable "basis.postgres" : produit un Service headless + un StatefulSet PostgreSQL.
On l'appelle DEUX fois (base de l'appli, base de Keycloak) => on écrit le YAML une seule fois (principe DRY).

Paramètres (dict) :
  root    : le contexte racine (le "." du template appelant)
  name    : nom du Service / StatefulSet / composant ("postgres" ou "keycloak-postgres")
  cfg     : le bloc de values correspondant (.Values.postgres ou .Values.keycloakPostgres)
  userKey : clé du Secret contenant le nom d'utilisateur
  passKey : clé du Secret contenant le mot de passe
*/}}
{{- define "basis.postgres" -}}
{{- $root := .root -}}
{{- $name := .name -}}
{{- $cfg := .cfg -}}
# Service HEADLESS (clusterIP: None) : pas d'IP virtuelle, le DNS renvoie directement le pod.

# Il donne au StatefulSet des noms stables : {{ $name }}-0.{{ $name }}
apiVersion: v1
kind: Service
metadata:
  name: {{ $name }}
  labels:
    {{- include "basis.labels" $root | nindent 4 }}
    app.kubernetes.io/component: {{ $name }}
spec:
  clusterIP: None
  selector:
    {{- include "basis.selectorLabels" (dict "root" $root "component" $name) | nindent 4 }}
  ports:
    - name: pg
      port: 5432
      targetPort: pg
---
# StatefulSet = pour les applications AVEC ÉTAT : nom de pod stable ({{ $name }}-0) et
# un disque (PVC) propre à chaque pod, conservé quand le pod est recréé.
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: {{ $name }}
  labels:
    {{- include "basis.labels" $root | nindent 4 }}
    app.kubernetes.io/component: {{ $name }}
spec:
  serviceName: {{ $name }}          # lie le StatefulSet au Service headless ci-dessus
  replicas: 1                       # répliquer Postgres demande une vraie réplication (autre sujet)
  selector:
    matchLabels:
      {{- include "basis.selectorLabels" (dict "root" $root "component" $name) | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "basis.labels" $root | nindent 8 }}
        app.kubernetes.io/component: {{ $name }}
    spec:
      serviceAccountName: basis
      automountServiceAccountToken: false
      terminationGracePeriodSeconds: 60
      securityContext:
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: postgres
          image: {{ $cfg.image }}
          ports:
            - name: pg
              containerPort: 5432
          env:
            - name: POSTGRES_DB
              value: {{ $cfg.database | quote }}
            - name: POSTGRES_USER
              valueFrom:
                secretKeyRef:
                  name: basis-secrets
                  key: {{ .userKey }}
            - name: POSTGRES_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: basis-secrets
                  key: {{ .passKey }}
            # Sous-dossier du volume : évite l'erreur "directory not empty" (lost+found à la racine du disque)
            - name: PGDATA
              value: /var/lib/postgresql/data/pgdata
          volumeMounts:
            - name: data
              mountPath: /var/lib/postgresql/data
          # readiness : "prêt à recevoir du trafic ?"  -> sinon le pod est retiré du Service
          readinessProbe:
            exec:
              command:
                - sh
                - -c
                - pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB"
            initialDelaySeconds: 5
            periodSeconds: 10
            timeoutSeconds: 5
          # liveness : "est-il vivant ?" -> sinon K8s redémarre le conteneur
          livenessProbe:
            exec:
              command:
                - sh
                - -c
                - pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB"
            initialDelaySeconds: 30
            periodSeconds: 20
            timeoutSeconds: 5
            failureThreshold: 6
          resources:
            {{- toYaml $cfg.resources | nindent 12 }}
  # Un PVC est créé automatiquement par pod : data-{{ $name }}-0. Il est lié à un PV fourni par la StorageClass.
  volumeClaimTemplates:
    - metadata:
        name: data
      spec:
        accessModes: ["ReadWriteOnce"]     # monté en écriture par un seul nœud à la fois
        {{- with $cfg.persistence.storageClass }}
        storageClassName: {{ . | quote }}
        {{- end }}
        resources:
          requests:
            storage: {{ $cfg.persistence.size }}
{{- end }}
