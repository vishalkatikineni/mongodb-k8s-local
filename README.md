# MongoDB Kubernetes Multi-Cluster Deployment POC

This project demonstrates a production-ready multi-cluster deployment of MongoDB using the MongoDB Kubernetes Operator with Istio service mesh for cross-cluster service discovery and communication.

## Overview

This proof-of-concept showcases how to deploy and manage MongoDB across multiple Kubernetes clusters using:

- **k3d (k3s in Docker)**: Lightweight Kubernetes clusters for local development
- **Istio Service Mesh**: Multi-primary on different networks architecture with East-West Gateways
- **MongoDB Kubernetes Operator**: Centralized management of MongoDB instances across all clusters
- **Modular Makefile**: Clean, organized automation for setup, deployment, and teardown

**Perfect for:**
- Learning Istio multi-cluster patterns
- Testing MongoDB cross-cluster deployments
- Understanding service mesh architectures
- Local development and experimentation

## Architecture

The setup consists of three k3d (k3s in Docker) clusters:
- **mongodb-local-central-cluster**: Central control cluster (with MongoDB Operator)
- **mongodb-local-member-cluster1**: Member cluster 1
- **mongodb-local-member-cluster2**: Member cluster 2

Each cluster has:
- 1 server node
- 1 agent node
- Istio service mesh installed with multi-network configuration
- East-West Gateway for cross-cluster traffic
- A dedicated `mongodb` namespace

**Key Features:**
- **Modular Makefile Structure**: Organized into separate files for clusters, Istio, and MongoDB
- **Shared Docker Network**: All clusters connected via `k3d-multicluster` network for direct communication
- **Cross-Cluster Service Mesh**: Istio enables service discovery and encrypted communication across clusters
- **Centralized Operator**: MongoDB Kubernetes Operator deployed only on the central cluster manages MongoDB instances across all clusters

## Prerequisites

Before starting, ensure you have the following tools installed:

1. **Docker**: [Install Docker](https://docs.docker.com/get-docker/)

2. **k3d**: [Install k3d](https://k3d.io/)
   ```bash
   # macOS
   brew install k3d
   
   # Linux
   curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
   
   # Or download binary directly
   wget -q -O - https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
   ```

3. **kubectl**: [Install kubectl](https://kubernetes.io/docs/tasks/tools/)
   ```bash
   # macOS
   brew install kubectl
   
   # Linux
   curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
   chmod +x kubectl
   sudo mv kubectl /usr/local/bin/
   ```

4. **kubectl mongodb plugin**: [Install kubectl-mongodb plugin](https://github.com/mongodb/mongodb-kubernetes-operator/blob/master/docs/install-plugin.md)
   ```bash
   # Using krew (recommended)
   kubectl krew install mongodb
   
   # Or download directly
   # For the latest release, visit: https://github.com/mongodb/mongodb-kubernetes-operator/releases
   # Download kubectl-mongodb for your platform and place it in your PATH
   ```

5. **Helm**: [Install Helm](https://helm.sh/docs/intro/install/)
   ```bash
   # macOS
   brew install helm
   
   # Linux
   curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
   ```

6. **istioctl**: [Install Istio CLI](https://istio.io/latest/docs/setup/getting-started/)
   ```bash
   curl -L https://istio.io/downloadIstio | sh -
   cd istio-*
   export PATH=$PWD/bin:$PATH
   ```

7. **jq**: JSON processor for parsing cluster information
   ```bash
   # macOS
   brew install jq
   
   # Linux
   sudo apt-get install jq  # Debian/Ubuntu
   sudo yum install jq      # RHEL/CentOS
   ```

## Quick Start

### 1. View Available Commands

```bash
make help
# Or simply
make
```

### 2. Create the Multi-Cluster Environment

This will create all three k3d clusters, configure a shared Docker network, install Istio with East-West Gateways on all clusters, and deploy the MongoDB operator **only on the central control cluster** using the official [MongoDB Helm chart](https://github.com/mongodb/mongodb-kubernetes/tree/master/helm_chart):

```bash
make local
```

**What happens during setup:**
1. ✅ Prerequisites check (k3d, kubectl, helm, istioctl, jq)
2. ✅ Create shared Docker network `k3d-multicluster`
3. ✅ Create 3 k3d clusters with proper TLS SANs
4. ✅ Generate Istio certificates (shared root CA)
5. ✅ Install Istio on all clusters with multi-network config
6. ✅ Deploy East-West Gateways for cross-cluster traffic
7. ✅ Configure remote secrets for endpoint discovery
8. ✅ Configure mesh networks
9. ✅ Install MongoDB Operator on central cluster only

**Important:** The MongoDB Kubernetes Operator is only installed on `mongodb-local-central-cluster`. The member clusters can host MongoDB instances that are managed by the central operator through Istio's service mesh.

### 3. Verify Installation

Check the status of all clusters:

```bash
make status
```

Or verify the installation in detail:

```bash
make verify-installation
```

### 4. Switch Between Clusters

```bash
# Switch to central cluster
kubectl config use-context k3d-mongodb-local-central-cluster

# Switch to member cluster 1
kubectl config use-context k3d-mongodb-local-member-cluster1

# Switch to member cluster 2
kubectl config use-context k3d-mongodb-local-member-cluster2
```

### 5. List All Clusters

```bash
make list-clusters
```

### 6. Clean Up

Remove all clusters and resources:

```bash
make clean
```

## Istio Multi-Cluster Setup

The project automatically sets up a complete Istio multi-cluster service mesh with **multi-primary on different networks** configuration using East-West Gateways for cross-cluster traffic.

### Automatic Setup (via `make local`)

When you run `make local`, the following Istio configuration is automatically performed:

1. **Certificate Generation**: Creates a shared root CA and intermediate CAs for all clusters
2. **Istio Installation**: Installs Istio on all clusters with multi-network configuration
3. **East-West Gateways**: Deploys gateways on all clusters for cross-network traffic
4. **Remote Secrets**: Creates secrets for cross-cluster endpoint discovery
5. **Network Configuration**: Each cluster on a separate Istio network (network1, network2, network3)
6. **Mesh Networks**: Configures routing through East-West Gateways

### Manual Istio Setup (Step-by-Step)

If you prefer to set up Istio manually or need to reinstall:

```bash
# Generate certificates
make generate-istio-certs

# Create certificate secrets in all clusters
make create-istio-secrets

# Install Istio on all clusters
make install-istio

# Install East-West Gateways
make install-eastwest-gateways

# Configure cross-cluster communication
make create-remote-secrets
make configure-mesh-networks
```

### What Gets Configured

**Certificate Authority Structure:**
```
Root CA (shared across all clusters)
├── Intermediate CA for mongodb-local-central-cluster
├── Intermediate CA for mongodb-local-member-cluster1
└── Intermediate CA for mongodb-local-member-cluster2
```

**Istio Configuration per Cluster:**

| Cluster | Mesh ID | Network | East-West Gateway |
|---------|---------|---------|-------------------|
| mongodb-local-central-cluster | mesh1 | network1 | ✅ Port 15443 |
| mongodb-local-member-cluster1 | mesh1 | network2 | ✅ Port 15443 |
| mongodb-local-member-cluster2 | mesh1 | network3 | ✅ Port 15443 |

**Features Enabled:**
- **Multi-Network Architecture**: Each cluster on a separate Istio network
- **East-West Gateways**: Enable cross-network service discovery and traffic routing
- **Mutual TLS**: All cross-cluster traffic encrypted via Istio mTLS
- **Endpoint Discovery**: Remote secrets allow automatic service discovery across clusters
- **Shared Root CA**: Ensures trust across all clusters

### Verifying Istio Setup

```bash
# Check Istio is running on all clusters
kubectl get pods -n istio-system --context=k3d-mongodb-local-central-cluster
kubectl get pods -n istio-system --context=k3d-mongodb-local-member-cluster1
kubectl get pods -n istio-system --context=k3d-mongodb-local-member-cluster2

# Check East-West Gateways are running
kubectl get svc -n istio-system --context=k3d-mongodb-local-central-cluster | grep eastwest
kubectl get pods -n istio-system -l istio=eastwestgateway --context=k3d-mongodb-local-central-cluster

# Verify remote secrets exist
kubectl get secrets -n istio-system --context=k3d-mongodb-local-member-cluster1 | grep istio-remote-secret

# Test cross-cluster connectivity
make verify-cross-cluster-connectivity
```

## Configuration

You can customize the deployment by setting environment variables:

### MongoDB Operator Version

```bash
# Install a specific version of the MongoDB operator (default: 1.5.0)
make local MONGODB_OPERATOR_VERSION=1.6.0
```

### Istio Version

```bash
# Use a specific Istio version (default: 1.23.5)
make local ISTIO_VERSION=1.24.0
```

### Combined Configuration

```bash
make local MONGODB_OPERATOR_VERSION=1.6.0 ISTIO_VERSION=1.24.0
```

## Modular Makefile Structure

The project uses a **modular Makefile structure** for better organization and maintainability:

```
mongodb-k8s-poc/
├── Makefile (106 lines)              # Main orchestration file
└── makefiles/
    ├── clusters.mk (87 lines)        # K3D cluster management
    ├── istio.mk (201 lines)          # Istio installation & configuration
    └── mongodb.mk (251 lines)        # MongoDB operator & verification
```

**Benefits:**
- ✨ **Modularity**: Each component in its own logical file
- ♻️ **Reusability**: Can use individual makefiles independently
- 🎯 **Maintainability**: Easier to understand and modify
- 🧪 **Testability**: Test each component separately
- 👥 **Collaboration**: Reduce merge conflicts

## Available Make Targets

All commands use: `make <target>`

### Main Targets

| Target | Description |
|--------|-------------|
| `help` | Display available commands and current configuration (default) |
| `local` | 🚀 **Main setup command** - Create and configure all k3d clusters |
| `status` | Show detailed status of all clusters including Helm releases |
| `clean` | Clean up all resources (uninstall operator, Istio, and delete clusters) |

### Cluster Management (makefiles/clusters.mk)

| Target | Description |
|--------|-------------|
| `check-prerequisites` | Verify all required tools are installed (k3d, kubectl, kubectl-mongodb, helm, istioctl, jq) |
| `create-shared-network` | Create a shared Docker network `k3d-multicluster` for all clusters |
| `create-clusters` | Create all k3d clusters with proper TLS SANs |
| `connect-clusters-to-shared-network` | Connect all clusters to the shared network |
| `delete-clusters` | Delete all k3d clusters |
| `delete-shared-network` | Delete the shared Docker network |
| `list-clusters` | List all k3d clusters |

### Istio Setup (makefiles/istio.mk)

| Target | Description |
|--------|-------------|
| `generate-istio-certs` | Generate root and intermediate CA certificates for Istio |
| `create-istio-secrets` | Create istio-system namespace and certificate secrets |
| `install-istio` | Install Istio on all clusters with multi-network configuration |
| `install-eastwest-gateways` | Install East-West Gateways on all clusters for cross-network traffic |
| `create-remote-secrets` | Create remote secrets for cross-cluster endpoint discovery |
| `configure-mesh-networks` | Configure MeshNetworks for East-West Gateway routing |
| `configure-istio-multicluster` | Configure Istio for multi-cluster communication (calls create-remote-secrets) |
| `uninstall-istio` | Uninstall Istio from all clusters |
| `clean-istio-certs` | Clean up generated Istio certificates |

### MongoDB Management (makefiles/mongodb.mk)

| Target | Description |
|--------|-------------|
| `create-mongodb-namespaces` | Create mongodb namespace on all clusters |
| `create-rbac-resources` | Create service account, role, rolebindings for multi-cluster setup |
| `verify-namespaces` | Verify mongodb namespace exists on all clusters with proper labels |
| `add-mongodb-helm-repo` | Add MongoDB Helm repository |
| `create-member-list-configmap` | Create member list ConfigMap for multi-cluster setup |
| `setup-mck-multicluster` | Setup multi-cluster communication for MongoDB |
| `fix-mongodb-rbac` | Fix missing RBAC permissions for MongoDB Operator |
| `install-mongodb-operator` | Install MongoDB Kubernetes Operator on central control cluster only |
| `uninstall-mongodb-operator` | Uninstall MongoDB Kubernetes Operator from central control cluster |
| `restart-mongodb-workloads` | Restart MongoDB workloads to pick up new Istio sidecar configuration |
| `debug-operator` | Debug MongoDB Operator installation issues |
| `rollback-mongodb-operator` | Rollback MongoDB Operator to previous revision |
| `clean-mongodb-resources` | Clean up MongoDB ConfigMaps and Secrets |
| `verify-installation` | Verify the installation on all clusters |
| `verify-cross-cluster-connectivity` | Verify cross-cluster service connectivity via East-West Gateways |

## Deploying MongoDB

After the environment is set up, you can deploy MongoDB instances. Here's an example MongoDB replica set deployment:

```yaml
# mongodb-deployment.yaml
apiVersion: v1
kind: Secret
metadata:
  name: mongodb-admin-user
  namespace: mongodb
type: Opaque
stringData:
  password: your-secure-password
---
apiVersion: mongodbcommunity.mongodb.com/v1
kind: MongoDBCommunity
metadata:
  name: mongodb-replica-set
  namespace: mongodb
spec:
  members: 3
  type: ReplicaSet
  version: "6.0.5"
  security:
    authentication:
      modes: ["SCRAM"]
  users:
    - name: admin
      db: admin
      passwordSecretRef:
        name: mongodb-admin-user
      roles:
        - name: clusterAdmin
          db: admin
        - name: userAdminAnyDatabase
          db: admin
      scramCredentialsSecretName: mongodb-admin-user
  additionalMongodConfig:
    storage.wiredTiger.engineConfig.journalCompressor: zlib
```

Deploy to a cluster:

```bash
kubectl config use-context k3d-mongodb-local-central-cluster
kubectl apply -f mongodb-deployment.yaml
```

## Multi-Cluster Communication with Istio

This project implements **Istio multi-primary on different networks** architecture with East-West Gateways for cross-cluster service discovery and communication.

### Cross-Cluster Service Discovery

Services in one cluster can be accessed from another cluster using standard Kubernetes service names. Istio automatically routes traffic through the East-West Gateways:

```bash
# From a pod in central cluster, you can access services in member clusters:
curl helloworld.sample.svc.cluster.local:5000
nc -zv mongodb-svc.mongodb.svc 27017
```

### Key Features

1. **Multi-Network Architecture**: Each cluster on a separate Istio network (network1, network2, network3)
2. **East-West Gateways**: Enable cross-network service discovery and traffic routing on port 15443
3. **Automatic Endpoint Discovery**: Remote secrets allow each cluster to discover services in all other clusters
4. **Mutual TLS**: All cross-cluster traffic encrypted via Istio mTLS
5. **Shared Root CA**: Ensures trust and secure communication across all clusters
6. **Docker Network Integration**: Clusters connected via `k3d-multicluster` Docker network

### Network Architecture

```
┌───────────────────────────────────────────────────────────────────────┐
│                        Istio Mesh (mesh1)                             │
│                   Multi-Primary on Different Networks                  │
├───────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  ┌──────────────────────┐   ┌──────────────────────┐                 │
│  │   Central Cluster    │   │  Member Cluster 1    │                 │
│  │    (network1)        │   │    (network2)        │                 │
│  │                      │   │                      │                 │
│  │  ┌───────────────┐   │   │  ┌───────────────┐   │                 │
│  │  │   Services    │   │   │  │   Services    │   │                 │
│  │  │  + Operator   │   │   │  │  (MongoDB)    │   │                 │
│  │  └───────┬───────┘   │   │  └───────┬───────┘   │                 │
│  │          │           │   │          │           │                 │
│  │  ┌───────▼────────┐  │   │  ┌───────▼────────┐  │                 │
│  │  │ East-West GW   │◄─┼───┼─►│ East-West GW   │  │                 │
│  │  │   :15443       │  │   │  │   :15443       │  │                 │
│  │  └────────────────┘  │   │  └────────────────┘  │                 │
│  └──────────────────────┘   └──────────────────────┘                 │
│           │                           │                                │
│           │   k3d-multicluster        │                                │
│           │   Docker Network          │                                │
│           │                           │                                │
│  ┌────────▼───────────────────────────▼───────────┐                   │
│  │          Member Cluster 2                      │                   │
│  │            (network3)                          │                   │
│  │                                                │                   │
│  │          ┌───────────────┐                     │                   │
│  │          │   Services    │                     │                   │
│  │          │  (MongoDB)    │                     │                   │
│  │          └───────┬───────┘                     │                   │
│  │                  │                             │                   │
│  │          ┌───────▼────────┐                    │                   │
│  │          │ East-West GW   │                    │                   │
│  │          │   :15443       │                    │                   │
│  │          └────────────────┘                    │                   │
│  └────────────────────────────────────────────────┘                   │
│                                                                         │
└───────────────────────────────────────────────────────────────────────┘
        Cross-cluster traffic flows through East-West Gateways
```

### Verifying Cross-Cluster Connectivity

Test cross-cluster service connectivity:

```bash
make verify-cross-cluster-connectivity
```

Or manually test from a pod:

```bash
# Deploy a test pod in central cluster
kubectl run curl-test --image=curlimages/curl:latest \
  --context=k3d-mongodb-local-central-cluster \
  -n sample \
  -- sh -c "while true; do sleep 3600; done"

# Wait for pod to be ready
kubectl wait --for=condition=ready pod/curl-test \
  --context=k3d-mongodb-local-central-cluster \
  -n sample \
  --timeout=60s

# Test connectivity to member cluster services
kubectl exec curl-test --context=k3d-mongodb-local-central-cluster -n sample -- \
  curl -v helloworld.sample.svc.cluster.local:5000
```

### How It Works

1. **Service Registration**: When a service is created, Istio registers it across all clusters via remote secrets
2. **DNS Resolution**: Service names resolve to the local East-West Gateway's IP address
3. **Gateway Routing**: East-West Gateway routes traffic to the appropriate cluster's services
4. **mTLS Encryption**: All traffic between clusters is encrypted using Istio's mutual TLS
5. **Load Balancing**: Istio handles load balancing across service endpoints in all clusters

### Troubleshooting East-West Gateway Connectivity

Check gateway status:

```bash
# Check East-West Gateway pods
kubectl get pods -n istio-system -l istio=eastwestgateway --context=k3d-mongodb-local-central-cluster

# Check gateway services
kubectl get svc -n istio-system istio-eastwestgateway --context=k3d-mongodb-local-central-cluster

# Check gateway logs
kubectl logs -n istio-system -l istio=eastwestgateway --context=k3d-mongodb-local-central-cluster
```

## Troubleshooting

### Prerequisites Check Fails

If the prerequisites check fails due to missing tools:

```bash
# Install kubectl mongodb plugin (recommended via krew)
kubectl krew install mongodb

# Or verify the plugin is in your PATH
kubectl plugin list | grep mongodb

# Verify installation
kubectl mongodb version

# Install jq if missing
brew install jq  # macOS
sudo apt-get install jq  # Linux
```

### Cluster Creation Fails

If cluster creation fails, clean up and try again:

```bash
make clean
make local
```

### Docker Network Issues

If you see network-related errors:

```bash
# Check if the shared network exists
docker network inspect k3d-multicluster

# Manually create if needed
docker network create k3d-multicluster

# Check cluster connectivity
docker network inspect k3d-multicluster | grep -A 10 Containers
```

### Istio Installation Issues

Check Istio pods are running:

```bash
kubectl config use-context k3d-mongodb-local-central-cluster
kubectl get pods -n istio-system

# Check for errors
kubectl describe pods -n istio-system
```

### East-West Gateway Issues

If East-West Gateways are not running:

```bash
# Check gateway status
kubectl get pods -n istio-system -l istio=eastwestgateway --all-contexts

# Check gateway logs for errors
kubectl logs -n istio-system -l istio=eastwestgateway --context=k3d-mongodb-local-central-cluster

# Reinstall gateways if needed
make install-eastwest-gateways
```

### MongoDB Operator Not Running

Check operator status:

```bash
kubectl config use-context k3d-mongodb-local-central-cluster
kubectl get pods -n mongodb
kubectl logs -n mongodb deployment/mongodb-enterprise-operator-multi-cluster

# Debug operator issues
make debug-operator
```

### Port Conflicts

If you encounter port conflicts, ensure no other processes are using the ports that k3d needs:

```bash
# Check for port conflicts
lsof -i :6443  # API server port
lsof -i :80    # HTTP
lsof -i :443   # HTTPS

# Delete and recreate clusters if needed
make clean
make local
```

### Cross-Cluster Service Discovery Not Working

If services from one cluster cannot be accessed from another:

**Solution 1: Check remote secrets exist**

```bash
# Verify remote secrets for endpoint discovery
kubectl get secrets -n istio-system \
  --context=k3d-mongodb-local-member-cluster1 | grep istio-remote-secret
```

You should see secrets for all other clusters. If missing:

```bash
make create-remote-secrets
```

**Solution 2: Verify East-West Gateways are ready**

```bash
# Check all gateways are running
kubectl get pods -n istio-system -l istio=eastwestgateway --all-contexts

# Check gateway services are accessible
kubectl get svc -n istio-system istio-eastwestgateway --all-contexts
```

**Solution 3: Verify MeshNetworks configuration**

```bash
# Check MeshNetworks configuration
kubectl get configmap istio -n istio-system \
  --context=k3d-mongodb-local-central-cluster \
  -o jsonpath='{.data.meshNetworks}' | jq

# Reconfigure if needed
make configure-mesh-networks
```

**Solution 4: Test connectivity manually**

```bash
# Deploy a test service and verify
make verify-cross-cluster-connectivity

# Or test manually
kubectl run -it --rm debug --image=curlimages/curl --restart=Never \
  --context=k3d-mongodb-local-central-cluster -n sample -- \
  curl -v helloworld.sample.svc.cluster.local:5000
```

## Useful Commands

### View Logs

```bash
# Istio logs
kubectl logs -n istio-system -l app=istiod

# MongoDB operator logs
kubectl logs -n mongodb -l app.kubernetes.io/name=mongodb-kubernetes-operator
```

### Check Resource Usage

```bash
kubectl top nodes
kubectl top pods -n mongodb
```

### Describe Resources

```bash
kubectl describe node -n mongodb
kubectl describe pod -n mongodb <pod-name>
```

## Installation Method

This project uses the official MongoDB Kubernetes Operator Helm chart from the [mongodb/mongodb-kubernetes](https://github.com/mongodb/mongodb-kubernetes/tree/master/helm_chart) repository. The Helm chart provides a production-ready installation with:

- Proper RBAC configuration
- CustomResourceDefinitions (CRDs)
- Configurable operator settings
- Easy version management and upgrades

The Helm repository is automatically added and updated when running `make local` or `make install-mongodb-operator`.

### Architecture Pattern: Single Operator, Multi-Cluster

The MongoDB Kubernetes Operator is deployed **only on the central control cluster** (`mongodb-local-central-cluster`). This follows a hub-and-spoke architecture where:

- **Central Cluster**: Hosts the MongoDB operator which manages all MongoDB resources
- **Member Clusters**: Host MongoDB instances but do not run the operator
- **Istio Service Mesh**: Provides service discovery and communication across all clusters

This pattern reduces operational overhead while maintaining centralized control over MongoDB deployments across all clusters.

## References

- [MongoDB Kubernetes Operator Helm Chart](https://github.com/mongodb/mongodb-kubernetes/tree/master/helm_chart)
- [Helm Documentation](https://helm.sh/docs/)
- [k3d Documentation](https://k3d.io/)
- [k3s Documentation](https://docs.k3s.io/)
- [Istio Documentation](https://istio.io/latest/docs/)
- [Istio Multi-Cluster Setup](https://istio.io/latest/docs/setup/install/multicluster/)
- [Istio Multi-Primary on Different Networks](https://istio.io/latest/docs/setup/install/multicluster/multi-primary_multi-network/)

## License

This is a proof-of-concept project for demonstration purposes.

