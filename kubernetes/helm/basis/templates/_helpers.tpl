{{/*
Le tiret bas _ au début dit à Helm : « ce fichier ne produit aucun objet Kubernetes ». Il contient seulement des blocs nommés (define) que
les autres fichiers appellent (include). L'idée est d'écrire une chose une seule fois plutôt que de la copier-coller 15 fois. Si tu veux la
changer, tu la changes à un endroit.
*/}}

{{/* Labels communs posés sur TOUS les objets (utiles pour filtrer : kubectl get all -l environment=dev) */}}
{{- define "basis.labels" -}}
app.kubernetes.io/name: basis
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
environment: {{ .Values.environment }}
{{- end }}

{{/*
Labels de SÉLECTION : ce que les Services/Deployments utilisent pour retrouver leurs pods.
Appel : include "basis.selectorLabels" (dict "root" . "component" "backend")
Ils ne doivent JAMAIS changer après le premier déploiement (le selector d'un Deployment est immuable).
*/}}
{{- define "basis.selectorLabels" -}}
app.kubernetes.io/name: basis
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{/*
Image complète : registry/repository:tag
Appel : include "basis.image" (dict "root" . "img" .Values.backend.image)
Si le tag est vide on retombe sur appVersion du Chart.yaml.
*/}}
{{- define "basis.image" -}}
{{- printf "%s/%s:%s" .root.Values.image.registry .img.repository (.img.tag | default .root.Chart.AppVersion | toString) -}}
{{- end }}

{{/* URL publique du front, ex: https://app.basis.example.com */}}
{{- define "basis.appUrl" -}}
{{- printf "%s://%s" .Values.ingress.scheme .Values.ingress.appHost -}}
{{- end }}

{{/* URL publique de Keycloak (celle que voit le NAVIGATEUR et qui se retrouve dans le claim "iss" du JWT) */}}
{{- define "basis.authUrl" -}}
{{- printf "%s://%s" .Values.ingress.scheme .Values.ingress.authHost -}}
{{- end }}

{{/*
Sécurité commune des conteneurs applicatifs (backend, frontend).
Utilisé dans securityContext: au niveau conteneur.
*/}}
{{- define "basis.containerSecurityContext" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities:
  drop: ["ALL"]
{{- end }}
