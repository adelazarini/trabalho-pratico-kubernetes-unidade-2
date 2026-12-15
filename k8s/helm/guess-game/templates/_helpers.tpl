{{- define "guess-game.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "guess-game.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "guess-game.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "guess-game.labels" -}}
helm.sh/chart: {{ include "guess-game.chart" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end -}}

{{- define "guess-game.postgresName" -}}
{{- printf "%s-postgres" (include "guess-game.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "guess-game.backendName" -}}
{{- printf "%s-backend" (include "guess-game.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "guess-game.frontendName" -}}
{{- printf "%s-web" (include "guess-game.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}
