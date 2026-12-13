{{- define "payments.image" -}}{{ .Values.image.repository }}:{{ .Values.image.tag }}{{- end -}}
{{- define "payments.labels" -}}
app.kubernetes.io/part-of: aws-sre-slo-lab
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}
