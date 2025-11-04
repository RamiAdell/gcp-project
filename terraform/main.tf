terraform {
  required_version = ">= 1.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# ==================== VPC NETWORK ====================

resource "google_compute_network" "vpc" {
  name                    = "gcp-vpc"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

# ==================== MANAGEMENT SUBNET ====================

resource "google_compute_subnetwork" "management_subnet" {
  name                     = "management-subnet"
  ip_cidr_range            = "10.0.1.0/24"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  private_ip_google_access = true
}

# ==================== RESTRICTED SUBNET ====================

resource "google_compute_subnetwork" "restricted_subnet" {
  name                     = "restricted-subnet"
  ip_cidr_range            = "10.0.2.0/24"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  private_ip_google_access = true
}

# ==================== CLOUD ROUTER ====================

resource "google_compute_router" "router" {
  name    = "nat-router"
  region  = var.region
  network = google_compute_network.vpc.id

  bgp {
    asn = 64514
  }
}

# ==================== NAT GATEWAY ====================

resource "google_compute_router_nat" "nat" {
  name                               = "nat-gateway"
  router                             = google_compute_router.router.name
  region                             = google_compute_router.router.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  # NAT only for management subnet
  subnetwork {
    name                    = google_compute_subnetwork.management_subnet.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# ==================== FIREWALL RULES ====================

# Allow SSH from IAP and management subnet
resource "google_compute_firewall" "allow_ssh" {
  name    = "allow-ssh"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["35.235.240.0/20", "10.0.1.0/24"]
  target_tags   = ["ssh-enabled"]
}

# Allow health checks from GCP load balancers
resource "google_compute_firewall" "allow_health_checks" {
  name    = "allow-health-checks"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["8080"]
  }

  source_ranges = ["35.191.0.0/16", "130.211.0.0/22"]
  target_tags   = ["gke-node"]
}

# Allow internal communication between subnets
resource "google_compute_firewall" "allow_internal" {
  name    = "allow-internal"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
  }

  allow {
    protocol = "udp"
  }

  allow {
    protocol = "icmp"
  }

  source_ranges = ["10.0.0.0/16"]
}

# Allow management subnet to access GKE control plane
resource "google_compute_firewall" "allow_mgmt_to_gke" {
  name    = "allow-mgmt-to-gke"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["443", "6443"]
  }

  source_ranges = ["10.0.1.0/24"]
  target_tags   = ["gke-node"]
}

# Allow GKE nodes to access control plane
resource "google_compute_firewall" "allow_gke_nodes_to_master" {
  name    = "allow-gke-nodes-to-master"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["443", "6443"]
  }

  source_ranges = ["10.0.2.0/24"]
  target_tags   = ["gke-node"]
}

# ==================== SERVICE ACCOUNT FOR GKE ====================

resource "google_service_account" "gke_node_sa" {
  account_id   = "gke-node-sa"
  display_name = "GKE Node Service Account"
}

# Grant minimal required permissions
resource "google_project_iam_member" "gke_node_logging" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.gke_node_sa.email}"
}

resource "google_project_iam_member" "gke_node_monitoring" {
  project = var.project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.gke_node_sa.email}"
}

resource "google_project_iam_member" "gke_node_artifact_registry" {
  project = var.project_id
  role    = "roles/artifactregistry.reader"
  member  = "serviceAccount:${google_service_account.gke_node_sa.email}"
}

# ==================== GKE CLUSTER ====================

resource "google_container_cluster" "primary" {
  name     = var.gke_cluster_name
  location = "${var.region}-b"

  # Remove default node pool immediately
  remove_default_node_pool = true
  initial_node_count       = 1
  deletion_protection      = false

  network    = google_compute_network.vpc.name
  subnetwork = google_compute_subnetwork.restricted_subnet.name

  # Private cluster configuration
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = true
    master_ipv4_cidr_block  = "172.16.0.0/28"
  }

  # Authorized networks - only management subnet can access
  master_authorized_networks_config {
    cidr_blocks {
      cidr_block   = "10.0.1.0/24"
      display_name = "management-subnet"
    }
  }

  # IP allocation for pods and services
  ip_allocation_policy {
    cluster_ipv4_cidr_block  = "10.4.0.0/14"
    services_ipv4_cidr_block = "10.8.0.0/20"
  }

  # Enable workload identity for better security
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # Addons configuration
  addons_config {
    http_load_balancing {
      disabled = false
    }
    horizontal_pod_autoscaling {
      disabled = false
    }
  }

  # Resource labels
  resource_labels = {
    environment = "production"
    managed_by  = "terraform"
  }
}

# ==================== GKE NODE POOL ====================

resource "google_container_node_pool" "primary_nodes" {
  name     = "primary-node-pool"
  location = "${var.region}-b"
  cluster  = google_container_cluster.primary.name

  # Initial node count
  node_count = 2

  # Autoscaling configuration
  autoscaling {
    min_node_count = 1
    max_node_count = 3
  }

  # Node configuration
  node_config {
    preemptible  = true
    machine_type = "e2-medium"
    disk_size_gb = 30
    disk_type    = "pd-standard"

    # Use custom service account
    service_account = google_service_account.gke_node_sa.email
    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform"
    ]

    # Network tags for firewall rules
    tags = ["gke-node", "restricted"]

    # Shielded instance for security
    shielded_instance_config {
      enable_secure_boot = true
    }

    # Metadata
    metadata = {
      disable-legacy-endpoints = "true"
    }

    # Workload identity
    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }

  # Node pool management
  management {
    auto_repair  = true
    auto_upgrade = true
  }
}

# ==================== MANAGEMENT VM ====================

resource "google_compute_instance" "management_vm" {
  name                      = "management-vm"
  machine_type              = "e2-medium"
  zone                      = "${var.region}-b"
  allow_stopping_for_update = true

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-11"
      size  = 20
      type  = "pd-standard"
    }
  }

  # Network configuration - no external IP
  network_interface {
    network    = google_compute_network.vpc.name
    subnetwork = google_compute_subnetwork.management_subnet.name
    # No access_config = no external IP
  }

  # Service account with necessary permissions
  service_account {
    email = google_service_account.gke_node_sa.email
    scopes = [
      "https://www.googleapis.com/auth/cloud-platform"
    ]
  }

  tags = ["management", "ssh-enabled"]

  metadata = {
    enable-oslogin = "true"
  }

  # Startup script to install required tools
  metadata_startup_script = <<-EOF
    #!/bin/bash
    apt-get update
    apt-get install -y kubectl google-cloud-sdk-gke-gcloud-auth-plugin git docker.io
    usermod -aG docker $USER
  EOF
}

# ==================== ARTIFACT REGISTRY ====================

resource "google_artifact_registry_repository" "docker_repo" {
  location      = var.region
  repository_id = "gcp-docker-repo"
  description   = "Private Docker repository for containerized applications"
  format        = "DOCKER"

  docker_config {
    immutable_tags = false
  }
}
