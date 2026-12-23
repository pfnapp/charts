{{/*
Shared helpers for worker (Deployment) and cronjob items.
All take a dict: root (chart root context), item (the list item), kind ("worker"|"cronjob"),
defaults (the workers.defaults / cronjobs.defaults map, may be empty).
*/}}

{{/* "true" when the item runs a custom image (own image.repository differing from nothing). */}}
{{- define "deploy.process.customImage" -}}
{{- if and .item.image .item.image.repository -}}true{{- else -}}false{{- end -}}
{{- end }}

{{/* "true" when the item inherits app env/envFrom/configmap/secret/externalSecret. */}}
{{- define "deploy.process.shareEnv" -}}
{{- if or (ne (include "deploy.process.customImage" .) "true") .item.shareEnv -}}true{{- else -}}false{{- end -}}
{{- end }}

{{/* Process-specific labels so pods and NetworkPolicies can target one item. */}}
{{- define "deploy.process.podLabels" -}}
app.kubernetes.io/process: {{ .item.name | quote }}
{{- end }}

{{/* Secure pod securityContext: defaults < root podSecurityContext < item podSecurityContext. */}}
{{- define "deploy.process.podSecurityContext" -}}
{{- $secure := true -}}
{{- if and .defaults (hasKey .defaults "secure") -}}{{- $secure = .defaults.secure -}}{{- end -}}
{{- $base := dict -}}
{{- if $secure -}}
{{- $base = dict "runAsNonRoot" true "seccompProfile" (dict "type" "RuntimeDefault") -}}
{{- end -}}
{{- $merged := mergeOverwrite $base (deepCopy (default (dict) .root.Values.podSecurityContext)) (deepCopy (default (dict) .item.podSecurityContext)) -}}
{{- if $merged -}}{{- toYaml $merged -}}{{- else -}}{}{{- end -}}
{{- end }}

{{/* Secure container securityContext. */}}
{{- define "deploy.process.securityContext" -}}
{{- $secure := true -}}
{{- if and .defaults (hasKey .defaults "secure") -}}{{- $secure = .defaults.secure -}}{{- end -}}
{{- $base := dict -}}
{{- if $secure -}}
{{- $base = dict "allowPrivilegeEscalation" false "capabilities" (dict "drop" (list "ALL")) -}}
{{- end -}}
{{- $merged := mergeOverwrite $base (deepCopy (default (dict) .root.Values.securityContext)) (deepCopy (default (dict) .item.securityContext)) -}}
{{- if $merged -}}{{- toYaml $merged -}}{{- else -}}{}{{- end -}}
{{- end }}

{{/* automountServiceAccountToken value: item > defaults > false. */}}
{{- define "deploy.process.automountToken" -}}
{{- if hasKey .item "automountServiceAccountToken" -}}{{ .item.automountServiceAccountToken }}
{{- else if and .defaults (hasKey .defaults "automountServiceAccountToken") -}}{{ .defaults.automountServiceAccountToken }}
{{- else -}}false{{- end -}}
{{- end }}

{{/* env + envFrom container blocks, honoring env isolation. */}}
{{- define "deploy.process.env" -}}
{{- $root := .root -}}
{{- $item := .item -}}
{{- $shared := eq (include "deploy.process.shareEnv" .) "true" -}}
{{- $envList := $item.env -}}
{{- if and (not $envList) $shared }}{{- $envList = $root.Values.env -}}{{- end -}}
{{- if $envList }}
env:
  {{- range $envList }}
  - name: {{ .name }}
    {{- if .value }}
    value: {{ .value | quote }}
    {{- else if .valueFrom }}
    valueFrom:
      {{- if .valueFrom.configMapKeyRef }}
      configMapKeyRef:
        name: {{ .valueFrom.configMapKeyRef.name }}
        key: {{ .valueFrom.configMapKeyRef.key }}
        {{- if .valueFrom.configMapKeyRef.optional }}
        optional: {{ .valueFrom.configMapKeyRef.optional }}
        {{- end }}
      {{- else if .valueFrom.secretKeyRef }}
      secretKeyRef:
        name: {{ .valueFrom.secretKeyRef.name }}
        key: {{ .valueFrom.secretKeyRef.key }}
        {{- if .valueFrom.secretKeyRef.optional }}
        optional: {{ .valueFrom.secretKeyRef.optional }}
        {{- end }}
      {{- else if .valueFrom.fieldRef }}
      fieldRef:
        fieldPath: {{ .valueFrom.fieldRef.fieldPath }}
      {{- else if .valueFrom.resourceFieldRef }}
      resourceFieldRef:
        resource: {{ .valueFrom.resourceFieldRef.resource }}
        {{- if .valueFrom.resourceFieldRef.containerName }}
        containerName: {{ .valueFrom.resourceFieldRef.containerName }}
        {{- end }}
        {{- if .valueFrom.resourceFieldRef.divisor }}
        divisor: {{ .valueFrom.resourceFieldRef.divisor }}
        {{- end }}
      {{- end }}
    {{- end }}
  {{- end }}
{{- end }}
{{- $envFromList := $item.envFrom -}}
{{- if and (not $envFromList) $shared }}{{- $envFromList = $root.Values.envFrom -}}{{- end -}}
{{- $hasES := or (and $root.Values.externalSecret $root.Values.externalSecret.enabled (ne $root.Values.externalSecret.autoEnvFrom false)) (and $root.Values.externalSecrets (gt (len $root.Values.externalSecrets) 0)) -}}
{{- if or (and $shared (or $root.Values.configMap.enabled $root.Values.secret.enabled $hasES)) $envFromList }}
envFrom:
  {{- if $shared }}
  {{- if $root.Values.configMap.enabled }}
  - configMapRef:
      name: {{ include "deploy.fullname" $root }}-config
  {{- end }}
  {{- if $root.Values.secret.enabled }}
  - secretRef:
      name: {{ include "deploy.fullname" $root }}-secret
  {{- end }}
  {{- if and $root.Values.externalSecret $root.Values.externalSecret.enabled (ne $root.Values.externalSecret.autoEnvFrom false) }}
  - secretRef:
      name: {{ $root.Values.externalSecret.target.name | default (printf "%s-secret" (include "deploy.fullname" $root)) }}
      {{- if $root.Values.externalSecret.optional }}
      optional: true
      {{- end }}
  {{- end }}
  {{- range $esIndex, $es := $root.Values.externalSecrets }}
  {{- if and (default true $es.enabled) (ne $es.autoEnvFrom false) }}
  - secretRef:
      name: {{ $es.target.name | default (printf "%s-%s-secret" (include "deploy.fullname" $root) ($es.name | default (printf "es-%d" $esIndex))) }}
      {{- if $es.optional }}
      optional: true
      {{- end }}
  {{- end }}
  {{- end }}
  {{- end }}
  {{- range $envFromList }}
  {{- if .configMapRef }}
  - configMapRef:
      name: {{ .configMapRef.name }}
      {{- if .configMapRef.optional }}
      optional: {{ .configMapRef.optional }}
      {{- end }}
  {{- else if .secretRef }}
  - secretRef:
      name: {{ .secretRef.name }}
      {{- if .secretRef.optional }}
      optional: {{ .secretRef.optional }}
      {{- end }}
  {{- end }}
  {{- end }}
{{- end }}
{{- end }}
