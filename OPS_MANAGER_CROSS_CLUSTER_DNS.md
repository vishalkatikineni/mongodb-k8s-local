# Ops Manager Cross-Cluster DNS Resolution

## Overview
This configuration enables MongoDB agents in member clusters to communicate with Ops Manager deployed in the central cluster by solving the DNS resolution problem for headless services across clusters.

## Problem
- Ops Manager's original `om-svc` is a **headless service** (ClusterIP: None)
- Headless services don't work with Istio's cross-cluster service discovery
- MongoDB agents in member clusters cannot resolve `om-svc.mongodb.svc.cluster.local`

## Solution
Two-part configuration:

### Central Cluster (`mongodb-local-central-cluster`)
**File:** `ops-manager/om-svc-clusterip.yaml`
- Creates a regular ClusterIP service (`om-svc-clusterip`)
- Istio can discover and route to this service across clusters
- Targets the same Ops Manager pods as the original headless service

### Member Clusters (`member-cluster1` & `member-cluster2`)
**File:** `ops-manager/om-svc-complete.yaml`
- **Kubernetes Service**: Provides local DNS resolution for `om-svc`
- **ServiceEntry**: Routes traffic to central cluster's `om-svc-clusterip` through East-West Gateway

## Makefile Targets

### Setup
```bash
make setup-ops-manager-cross-cluster-dns
```
Configures cross-cluster DNS for Ops Manager:
1. Creates `om-svc-clusterip` in central cluster
2. Creates `om-svc` Service + ServiceEntry in member clusters
3. Waits for Istio configuration propagation

**Note:** If MongoDB pods already exist, restart them:
```bash
make restart-mongodb-workloads
```

### Verify
```bash
make verify-ops-manager-dns
```
Verifies the configuration:
1. Checks services in all clusters
2. Verifies ServiceEntry resources
3. Tests DNS resolution from member cluster

### Cleanup
```bash
make clean-ops-manager-cross-cluster-dns
```
Removes all cross-cluster DNS configuration

## How It Works

```
MongoDB Agent (member-cluster1)
    ↓
DNS Query: om-svc.mongodb.svc.cluster.local
    ↓
CoreDNS resolves to local Service (10.43.51.16)
    ↓
Istio Sidecar intercepts traffic
    ↓
ServiceEntry routes to: 10.43.127.115 (network1)
    ↓
East-West Gateway (member-cluster1)
    ↓ mTLS
East-West Gateway (central-cluster)
    ↓
om-svc-clusterip (10.43.127.115)
    ↓
Ops Manager Pod (om-0)
```

## Architecture

### Central Cluster
```
om-svc (headless)          ←  Original service (ClusterIP: None)
om-svc-clusterip           ←  New ClusterIP service for Istio routing
  └─→ om-0 pod (10.42.1.18)
```

### Member Clusters
```
om-svc (ClusterIP)         ←  Local DNS resolution
ServiceEntry (om-svc-routing) ←  Routes to network1 (central)
  └─→ 10.43.127.115 (network1)
```

## Files

| File | Purpose | Applied To |
|------|---------|------------|
| `ops-manager/om-svc-clusterip.yaml` | Regular ClusterIP service | Central cluster |
| `ops-manager/om-svc-complete.yaml` | Service + ServiceEntry | Member clusters |
| `ops-manager/mongodb-ops-manager.yaml` | Ops Manager CR | Central cluster |

## Troubleshooting

### DNS Resolution Fails
```bash
# Check if services exist
kubectl get svc om-svc-clusterip -n mongodb --context=k3d-mongodb-local-central-cluster
kubectl get svc om-svc -n mongodb --context=k3d-mongodb-local-member-cluster1

# Check ServiceEntry
kubectl get serviceentry om-svc-routing -n mongodb --context=k3d-mongodb-local-member-cluster1

# Test DNS from member cluster
kubectl run test --image=busybox -n mongodb --context=k3d-mongodb-local-member-cluster1 -- sleep 3600
kubectl exec test -n mongodb --context=k3d-mongodb-local-member-cluster1 -- nslookup om-svc.mongodb.svc.cluster.local
```

### Agents Still Show Errors
```bash
# Restart MongoDB pods to clear DNS cache
make restart-mongodb-workloads

# Or manually:
kubectl delete pod --all -n mongodb --context=k3d-mongodb-local-member-cluster1
kubectl delete pod --all -n mongodb --context=k3d-mongodb-local-member-cluster2
```

### Verify Istio Configuration
```bash
# Check if om-svc-clusterip is discovered by Istio
kubectl exec -n istio-system deploy/istiod --context=k3d-mongodb-local-member-cluster1 -- \
  pilot-discovery request GET /debug/registryz | jq '.[] | select(.hostname | contains("om-svc"))'
```

## Integration with Full Workflow

After running `make local`, deploy Ops Manager:

```bash
# 1. Install MongoDB Operator
make install-mongodb-operator

# 2. Deploy Ops Manager
kubectl apply -f ops-manager/mongodb-ops-manager.yaml --context=k3d-mongodb-local-central-cluster

# 3. Wait for Ops Manager to be ready
kubectl wait --for=condition=ready pod/om-0 -n mongodb --timeout=600s --context=k3d-mongodb-local-central-cluster

# 4. Configure cross-cluster DNS
make setup-ops-manager-cross-cluster-dns

# 5. Restart MongoDB agents to pick up new DNS
make restart-mongodb-workloads

# 6. Verify
make verify-ops-manager-dns
```

## Key Benefits
- ✅ Enables cross-cluster communication for headless services
- ✅ MongoDB agents can resolve Ops Manager service
- ✅ Traffic secured with Istio mTLS
- ✅ Automatic failover through Istio service mesh
- ✅ No changes required to MongoDB Operator or Ops Manager



