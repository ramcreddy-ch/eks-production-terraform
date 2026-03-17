# 🚀 Production EKS Cluster — Terraform

**Author:** Ram  
**Version:** 1.0.0  
**Kubernetes:** 1.29  
**Terraform:** ≥ 1.7.0

A production-grade, battle-tested Amazon EKS cluster built with Terraform. Every AWS best practice, security control, and operational tool you need — codified and ready to deploy.

---

## 📐 Architecture Overview

```
┌──────────────────────────── AWS Account ─────────────────────────────────┐
│                                                                            │
│  ┌──────────────────────── VPC (10.0.0.0/16) ──────────────────────────┐  │
│  │                                                                      │  │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐                  │  │
│  │  │  Public AZ1 │  │  Public AZ2 │  │  Public AZ3 │  ← ALB / NLB    │  │
│  │  └──────┬──────┘  └──────┬──────┘  └──────┬──────┘                  │  │
│  │         │  NAT GW        │  NAT GW         │  NAT GW                 │  │
│  │  ┌──────▼──────┐  ┌──────▼──────┐  ┌──────▼──────┐                  │  │
│  │  │ Private AZ1 │  │ Private AZ2 │  │ Private AZ3 │  ← Worker Nodes  │  │
│  │  └─────────────┘  └─────────────┘  └─────────────┘                  │  │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐                  │  │
│  │  │  Intra AZ1  │  │  Intra AZ2  │  │  Intra AZ3  │  ← Control Plane │  │
│  │  └─────────────┘  └─────────────┘  └─────────────┘                  │  │
│  └──────────────────────────────────────────────────────────────────────┘  │
│                                                                            │
│  VPC Endpoints: S3, DynamoDB, ECR, STS, SSM, Secrets Manager, CW Logs    │
└────────────────────────────────────────────────────────────────────────────┘
```

---

## ✅ Features

### Core Infrastructure
| Feature | Details |
|---------|---------|
| **Multi-AZ VPC** | 3 AZs, public + private + intra subnets |
| **HA NAT Gateways** | One per AZ, no SPOF |
| **VPC Flow Logs** | CloudWatch, 30-day retention |
| **VPC Endpoints** | S3, DynamoDB, ECR, STS, SSM, Secrets Manager, CloudWatch |
| **EKS 1.29** | Latest stable Kubernetes version |
| **Private + Public Endpoint** | Cluster API accessible from VPN and within VPC |

### Security
| Feature | Details |
|---------|---------|
| **KMS Encryption** | Secrets, EBS volumes, EFS, CloudWatch logs, S3 |
| **IMDSv2 Required** | All node groups enforce hop-limit=2 |
| **IRSA** | Fine-grained IAM per service account |
| **Pod Security Standards** | Baseline/Restricted enforced via namespace labels |
| **Network Policies** | Default-deny, per-namespace allow rules |
| **OPA Gatekeeper** | Required labels, no privileged containers, resource limits |
| **Falco** | eBPF-based runtime security with Prometheus metrics |
| **GuardDuty** | EKS audit + malware protection enabled |
| **Inspector v2** | ECR, EC2, Lambda scanning |
| **Security Hub** | CIS Benchmark + AWS Foundational standards |
| **Secrets Store CSI** | AWS Secrets Manager → Kubernetes volumes |
| **External Secrets Operator** | Sync Secrets Manager / SSM → K8s secrets |

### Node Groups
| Pool | Type | Purpose |
|------|------|---------|
| `system` | ON_DEMAND m6i/m6a/m5 xlarge | CoreDNS, kube-proxy, system pods |
| `app_ondemand` | ON_DEMAND m6i/m6a/m5 2xlarge | Critical application workloads |
| `app_spot` | SPOT m6i/m6a/m5/m4 2xlarge | Cost-optimised workloads |
| `gpu` | ON_DEMAND g4dn | ML/AI workloads |
| `monitoring` | ON_DEMAND r6i xlarge | Prometheus, Loki, Grafana |

### Autoscaling
| Tool | Purpose |
|------|---------|
| **Karpenter** | Primary — just-in-time node provisioning with bin-packing |
| **Cluster Autoscaler** | Fallback for managed node group scaling |
| **KEDA** | Event-driven pod autoscaling (SQS, Kafka, Prometheus…) |
| **HPA** | CPU/memory pod autoscaling (via Metrics Server) |
| **VPA** | (Optional) Vertical pod autoscaling |

### Observability Stack
| Tool | Purpose |
|------|---------|
| **kube-prometheus-stack** | Prometheus + Grafana + Alertmanager |
| **Loki** | Log aggregation (S3 backend) |
| **Grafana Tempo** | Distributed tracing (S3 backend) |
| **Fluent Bit** | Log collection → Loki + CloudWatch |
| **CloudWatch Container Insights** | AWS-native metrics and logs |
| **ADOT** | AWS Distro for OpenTelemetry |
| **Kubecost** | Real-time cost visibility per namespace/team |

### GitOps / Delivery
| Tool | Purpose |
|------|---------|
| **ArgoCD** | GitOps continuous delivery |
| **Argo Rollouts** | Canary, blue-green, progressive delivery |

### Networking
| Tool | Purpose |
|------|---------|
| **AWS Load Balancer Controller** | Provision ALB/NLB from Kubernetes |
| **NGINX Ingress** | L7 routing, TLS termination |
| **External DNS** | Sync Kubernetes Ingress/Service → Route53 |
| **Cert Manager** | Automatic TLS certificates (Let's Encrypt / ACM) |

### Storage
| Resource | Details |
|----------|---------|
| **gp3 StorageClass** | Default, encrypted, 3000 IOPS, 125 MB/s |
| **gp3-retain StorageClass** | Retain policy for stateful workloads |
| **EFS StorageClass** | Shared RWX persistent storage |
| **Volume Snapshots** | snapshot-controller add-on enabled |

### Backup & DR
| Tool | Details |
|------|---------|
| **Velero** | Daily cluster backups to S3 + EBS snapshots, 90-day retention |

### Reliability
| Feature | Details |
|---------|---------|
| **PodDisruptionBudgets** | CoreDNS and all critical system components |
| **Topology Spread** | Zone-aware pod distribution |
| **Reloader** | Auto-restart pods on ConfigMap/Secret change |
| **Node Termination Handler** | Graceful spot draining via SQS |
| **Fargate Profiles** | Serverless pods for CoreDNS + `serverless` namespace |

---

## 📁 Repository Structure

```
.
├── versions.tf           # Provider + Terraform version constraints
├── providers.tf          # AWS, Kubernetes, Helm, kubectl providers
├── variables.tf          # All input variables with validation
├── locals.tf             # Computed locals, common tags
├── vpc.tf                # VPC, subnets, NAT GW, VPC endpoints
├── eks.tf                # EKS cluster, node groups, Fargate, KMS, EFS
├── irsa.tf               # IRSA roles for every add-on
├── karpenter.tf          # Karpenter, SQS, EventBridge, NodePool, EC2NodeClass
├── helm.tf               # All Helm releases (30+ tools)
├── security.tf           # PSS, NetworkPolicy, OPA constraints, PDBs, S3
├── outputs.tf            # All outputs
├── environments/
│   └── prod/
│       └── terraform.tfvars
├── scripts/
│   └── bootstrap.sh      # One-time: S3 backend + DynamoDB + OIDC role
└── .github/
    └── workflows/
        ├── terraform-plan.yml   # PR: fmt, tflint, checkov, plan, infracost
        └── terraform-apply.yml  # main: apply with approval gate
```

---

## 🚀 Quick Start

### Prerequisites

```bash
# Required tools
terraform >= 1.7.0
aws-cli >= 2.15
kubectl >= 1.29
helm >= 3.14
```

### 1 — Bootstrap (first time only)

```bash
export AWS_REGION=us-east-1
export GITHUB_ORG=your-github-org
export GITHUB_REPO=eks-production-terraform

chmod +x scripts/bootstrap.sh
./scripts/bootstrap.sh
```

### 2 — Configure backend

Uncomment the `backend "s3"` block in `versions.tf` and fill in the bucket/key printed by the bootstrap script.

### 3 — Customise variables

Edit `environments/prod/terraform.tfvars`:

```hcl
cluster_name                         = "my-prod-eks"
external_dns_domain_filters          = ["mycompany.com"]
route53_zone_id                      = "Z0123456789..."
acm_certificate_arn                  = "arn:aws:acm:..."
cluster_endpoint_public_access_cidrs = ["<your-vpn-ip>/32"]
```

### 4 — Deploy

```bash
terraform init
terraform plan  -var-file=environments/prod/terraform.tfvars
terraform apply -var-file=environments/prod/terraform.tfvars
```

### 5 — Connect kubectl

```bash
aws eks update-kubeconfig \
  --name ram-prod-eks \
  --region us-east-1

kubectl get nodes
kubectl get pods -A
```

---

## 🔐 GitHub Actions Setup

Add these secrets to your GitHub repository (**Settings → Secrets → Actions**):

| Secret | Value |
|--------|-------|
| `AWS_ROLE_ARN` | Output of `bootstrap.sh` |
| `SLACK_WEBHOOK_URL` | Your Slack incoming webhook |
| `INFRACOST_API_KEY` | From infracost.io |

The `production` GitHub Environment should require a **manual approval** before apply.

---

## 🔑 IAM Roles Created (IRSA)

| Role | Service Account | Purpose |
|------|----------------|---------|
| `*-aws-lbc` | `kube-system/aws-load-balancer-controller` | ALB/NLB provisioning |
| `*-external-dns` | `kube-system/external-dns` | Route53 sync |
| `*-cert-manager` | `cert-manager/cert-manager` | ACME/Route53 |
| `*-cluster-autoscaler` | `kube-system/cluster-autoscaler` | ASG scaling |
| `*-ebs-csi-driver` | `kube-system/ebs-csi-controller-sa` | EBS volumes |
| `*-efs-csi-driver` | `kube-system/efs-csi-controller-sa` | EFS volumes |
| `*-vpc-cni` | `kube-system/aws-node` | ENI allocation |
| `*-karpenter-controller` | `kube-system/karpenter` | Node provisioning |
| `*-velero` | `velero/velero` | S3 backup |
| `*-external-secrets` | `external-secrets/external-secrets-sa` | Secrets Manager |
| `*-secrets-store-csi` | `kube-system/secrets-store-csi-driver` | CSI secrets |
| `*-cloudwatch-observability` | `amazon-cloudwatch/cloudwatch-agent` | Metrics/logs |
| `*-fluent-bit` | `logging/fluent-bit` | Log shipping |

---

## 📊 Cost Optimisation

- **Spot instances** for non-critical workloads (up to 90% savings vs on-demand)
- **Karpenter** bin-packs pods before provisioning, reducing idle capacity
- **Cluster Autoscaler** scale-down: 5 min unneeded → terminate
- **Fargate** for sporadic workloads (pay per pod-second)
- **Kubecost** dashboards per namespace/team for chargeback
- **gp3 EBS** instead of gp2 (20% cheaper, better performance)
- **S3 lifecycle** on Velero backups: IA after 30d, Glacier after 60d

---

## 🧹 Destroy

```bash
# Remove Helm releases first to clean up AWS resources (LBs, etc.)
helm uninstall -n kube-system aws-load-balancer-controller
helm uninstall -n ingress-nginx ingress-nginx
helm uninstall -n velero velero

# Then destroy infrastructure
terraform destroy -var-file=environments/prod/terraform.tfvars
```

---

## 📚 References

- [EKS Best Practices Guide](https://aws.github.io/aws-eks-best-practices/)
- [Karpenter Docs](https://karpenter.sh/docs/)
- [terraform-aws-modules/eks](https://github.com/terraform-aws-modules/terraform-aws-eks)
- [AWS VPC CNI](https://github.com/aws/amazon-vpc-cni-k8s)

---

*Built with ❤️ by Ram — production-grade, zero shortcuts.*
# eks-production-terraform
