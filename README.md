# GCP Infrastructure - Simple & Production-Ready

A simplified GCP infrastructure with private GKE cluster, secure networking, and containerized application deployment.

## 🏗️ Architecture Overview

```
Internet → HTTP Load Balancer → Private GKE Cluster (Restricted Subnet)
                                 ├─ Application Pods (from GAR)
                                 └─ Redis

Management Subnet (10.0.1.0/24)
├─ Private Management VM
└─ NAT Gateway (for internet access)

Restricted Subnet (10.0.2.0/24)
├─ Private GKE Cluster (private control plane + nodes)
└─ NO direct internet access (uses Private Google Access)
```

## 📋 Key Features

✅ **Private VPC** with 2 subnets (management & restricted)  
✅ **Private GKE Cluster** with private control plane and nodes  
✅ **NAT Gateway** in management subnet for outbound internet  
✅ **No internet access** from restricted subnet  
✅ **Custom Service Account** for GKE nodes (not default)  
✅ **Artifact Registry** for private Docker images  
✅ **Authorized Networks** - only management subnet can access GKE  
✅ **HTTP Load Balancer** for public access to application  

## 📋 Prerequisites

Before you start, ensure you have:

- **GCP Account** with billing enabled
- **Terraform** >= 1.0
- **gcloud CLI** installed and configured
- **kubectl** >= 1.20
- **Docker** installed
- **GCP Project ID** ready

## 🚀 Quick Start Guide

### Step 1: Set Up GCP Authentication

```bash
# Login to GCP
gcloud auth login

# Set your project
gcloud config set project YOUR_PROJECT_ID

# Create service account for Terraform
gcloud iam service-accounts create terraform-sa \
  --display-name="Terraform Service Account"

# Grant necessary roles
gcloud projects add-iam-policy-binding YOUR_PROJECT_ID \
  --member="serviceAccount:terraform-sa@YOUR_PROJECT_ID.iam.gserviceaccount.com" \
  --role="roles/editor"

# Create and download key
gcloud iam service-accounts keys create terraform-key.json \
  --iam-account=terraform-sa@YOUR_PROJECT_ID.iam.gserviceaccount.com

# Set environment variable for Terraform
$env:GOOGLE_APPLICATION_CREDENTIALS="$(Get-Location)\terraform-key.json"
```

**⚠️ IMPORTANT**: Add `terraform-key.json` to `.gitignore` to prevent credential exposure!

### Step 2: Enable Required GCP APIs

```bash
gcloud services enable compute.googleapis.com
gcloud services enable container.googleapis.com
gcloud services enable artifactregistry.googleapis.com
gcloud services enable servicenetworking.googleapis.com
```

### Step 3: Configure Terraform Variables

Edit `terraform/terraform.tfvars`:

```hcl
project_id = "YOUR_PROJECT_ID"
region     = "us-central1"
```

### Step 4: Deploy Infrastructure with Terraform

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

⏱️ This will take approximately **10-15 minutes** to create all resources.

### Step 5: Connect to Management VM

```bash
# SSH into the management VM
gcloud compute ssh management-vm --zone=us-central1-b --project=YOUR_PROJECT_ID

# Configure kubectl (run from inside the VM)
gcloud container clusters get-credentials private-gke-cluster \
  --zone=us-central1-b \
  --project=YOUR_PROJECT_ID
  
# Verify connection
kubectl get nodes
```

### Step 6: Build and Push Docker Image

From the management VM or your local machine (with proper access):

```bash
# Clone the application repository
git clone https://github.com/ahmedzak7/GCP-2025.git
cd GCP-2025/DevOps-Challenge-Demo-Code-master

# Build the Docker image
docker build -t codemaster-app:latest .

# Tag for Artifact Registry
docker tag codemaster-app:latest \
  us-central1-docker.pkg.dev/YOUR_PROJECT_ID/gcp-docker-repo/codemaster-app:latest

# Authenticate Docker with GCP
gcloud auth configure-docker us-central1-docker.pkg.dev

# Push to Artifact Registry
docker push us-central1-docker.pkg.dev/YOUR_PROJECT_ID/gcp-docker-repo/codemaster-app:latest
```

### Step 7: Create Image Pull Secret

From the management VM:

```bash
# Create the secret for pulling images from GAR
kubectl create secret docker-registry gar-secret \
  --docker-server=us-central1-docker.pkg.dev \
  --docker-username=_json_key \
  --docker-password="$(cat ~/terraform-key.json)" \
  --namespace=production
```

### Step 8: Deploy Application to Kubernetes

Update the image URL in `k8s/deployment.yaml` with your project ID, then:

```bash
# From management VM
kubectl apply -f k8s/

# Check deployment status
kubectl get pods -n production
kubectl get services -n production
```

### Step 9: Access Your Application

```bash
# Get the Load Balancer external IP
kubectl get service codemaster-service -n production

# Wait for EXTERNAL-IP to appear (may take 2-3 minutes)
# Access via browser: http://<EXTERNAL-IP>
```

## 📁 Project Structure

```
gcp-simple-project/
├── terraform/
│   ├── main.tf              # Main infrastructure code
│   ├── variables.tf         # Variable definitions
│   ├── outputs.tf           # Output values
│   └── terraform.tfvars     # Your configuration values
├── k8s/
│   ├── namespace.yaml       # Kubernetes namespace
│   ├── configmap.yaml       # Application configuration
│   ├── deployment.yaml      # Application & Redis deployment
│   └── service.yaml         # LoadBalancer service
├── docker/
│   └── Dockerfile           # Docker image definition
├── .gitignore
└── README.md
```

## 🔒 Security Highlights

- **No Public IPs** on VMs or GKE nodes
- **Private GKE Control Plane** - not exposed to internet
- **Authorized Networks** - only management subnet can access cluster
- **Custom Service Account** with minimal permissions
- **Private Google Access** for accessing GCP services
- **NAT Gateway** for controlled outbound access
- **Firewall Rules** restricting traffic between subnets

## 🐛 Troubleshooting

### Issue: Can't connect to GKE cluster
```bash
# Ensure you're on the management VM
# Check authorized networks in GKE cluster settings
gcloud container clusters describe private-gke-cluster \
  --zone=us-central1-b \
  --format="value(masterAuthorizedNetworksConfig)"
```

### Issue: Pods can't pull images from GAR
```bash
# Verify the image pull secret exists
kubectl get secrets -n production

# Check pod events
kubectl describe pod <POD_NAME> -n production
```

### Issue: Load Balancer not getting external IP
```bash
# Check service status
kubectl describe service codemaster-service -n production

# Check firewall rules for health checks
gcloud compute firewall-rules list --filter="name~health"
```

### Issue: Application not responding
```bash
# Check pod logs
kubectl logs -f deployment/codemaster-app -n production

# Check pod status
kubectl get pods -n production -o wide
```

## 🧹 Cleanup

To delete all resources and avoid charges:

```bash
# Delete Kubernetes resources
kubectl delete namespace production

# Destroy Terraform infrastructure
cd terraform
terraform destroy

# Delete service account key
rm terraform-key.json

# Optional: Delete the service account
gcloud iam service-accounts delete terraform-sa@YOUR_PROJECT_ID.iam.gserviceaccount.com
```

## 📊 Cost Estimation

Approximate monthly costs (may vary by region):
- GKE Cluster: ~$75/month
- E2-medium VM: ~$25/month
- Load Balancer: ~$20/month
- NAT Gateway: ~$45/month
- Storage & Network: ~$10/month

**Total: ~$175/month** (using preemptible nodes)

## 📚 Resources & Documentation

- [GCP VPC Documentation](https://cloud.google.com/vpc/docs)
- [GKE Private Clusters](https://cloud.google.com/kubernetes-engine/docs/how-to/private-clusters)
- [Artifact Registry](https://cloud.google.com/artifact-registry/docs)
- [Terraform GCP Provider](https://registry.terraform.io/providers/hashicorp/google/latest/docs)

## 🎯 What's Next?

- [ ] Set up Cloud Build for CI/CD
- [ ] Implement Cloud Armor for DDoS protection
- [ ] Add Cloud CDN for better performance
- [ ] Configure Cloud Monitoring & Logging
- [ ] Set up backup strategies
- [ ] Implement Infrastructure as Code validation

---

**Version**: 1.0  
**Status**: Production-Ready  
**Author**: Simplified from best practices

🌟 **Happy Deploying!**
