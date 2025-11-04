# ==================== OUTPUTS ====================

output "vpc_network_name" {
  description = "VPC network name"
  value       = google_compute_network.vpc.name
}

output "management_subnet_cidr" {
  description = "Management subnet CIDR range"
  value       = google_compute_subnetwork.management_subnet.ip_cidr_range
}

output "restricted_subnet_cidr" {
  description = "Restricted subnet CIDR range"
  value       = google_compute_subnetwork.restricted_subnet.ip_cidr_range
}

output "gke_cluster_name" {
  description = "GKE Cluster name"
  value       = google_container_cluster.primary.name
}

output "gke_cluster_endpoint" {
  description = "GKE Cluster endpoint (private)"
  value       = google_container_cluster.primary.endpoint
  sensitive   = true
}

output "gke_cluster_location" {
  description = "GKE Cluster location"
  value       = google_container_cluster.primary.location
}

output "artifact_registry_url" {
  description = "Artifact Registry Repository URL"
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.docker_repo.repository_id}"
}

output "management_vm_name" {
  description = "Management VM name"
  value       = google_compute_instance.management_vm.name
}

output "management_vm_internal_ip" {
  description = "Internal IP of management VM"
  value       = google_compute_instance.management_vm.network_interface[0].network_ip
}

output "gke_node_service_account" {
  description = "Service Account email for GKE Nodes"
  value       = google_service_account.gke_node_sa.email
}

output "connection_command" {
  description = "Command to SSH into management VM"
  value       = "gcloud compute ssh ${google_compute_instance.management_vm.name} --zone=${google_compute_instance.management_vm.zone} --project=${var.project_id}"
}

output "kubectl_config_command" {
  description = "Command to configure kubectl (run from management VM)"
  value       = "gcloud container clusters get-credentials ${google_container_cluster.primary.name} --zone=${google_container_cluster.primary.location} --project=${var.project_id}"
}
