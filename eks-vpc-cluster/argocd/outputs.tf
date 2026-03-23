output "argocd_namespace" {
  description = "Namespace where ArgoCD is deployed"
  value       = kubernetes_namespace.argo.metadata[0].name
}

output "argocd_chart_version" {
  description = "Deployed ArgoCD Helm chart version"
  value       = helm_release.argo.version
}
