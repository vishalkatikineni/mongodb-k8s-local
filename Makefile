# MongoDB Kubernetes Multi-Cluster Deployment with Istio
# ========================================================
#
# Main orchestration file for k3d multi-cluster MongoDB deployment
# Modular structure with separate makefiles for each component

# Configuration Variables
# =======================
MONGODB_OPERATOR_VERSION ?= 1.5.0
ISTIO_VERSION ?= 1.23.5
MONGODB_HELM_REPO := https://mongodb.github.io/helm-charts
MONGODB_HELM_CHART := mongodb/mongodb-kubernetes
MONGODB_RELEASE_NAME := mongodb-enterprise-operator-multi-cluster
CENTRAL_CLUSTER := mongodb-local-central-cluster
MEMBER_CLUSTER1 := mongodb-local-member-cluster1
MEMBER_CLUSTER2 := mongodb-local-member-cluster2
CLUSTERS := $(CENTRAL_CLUSTER) $(MEMBER_CLUSTER1) $(MEMBER_CLUSTER2)
MEMBER_CLUSTERS := $(MEMBER_CLUSTER1) $(MEMBER_CLUSTER2)
MONGODB_NAMESPACE := mongodb

# Color output
GREEN  := \033[0;32m
YELLOW := \033[0;33m
RED    := \033[0;31m
NC     := \033[0m # No Color

# Include modular makefiles
# ==========================
include makefiles/clusters.mk
include makefiles/istio.mk
include makefiles/mongodb.mk

# Main Targets
# ============

.PHONY: help
help: ## Display this help message
	@echo "$(GREEN)MongoDB Kubernetes Multi-Cluster Deployment$(NC)"
	@echo "=============================================="
	@echo ""
	@echo "Available targets:"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sed 's/^[^:]*://' | awk 'BEGIN {FS = "##"}; {split($$1, a, /[ :]/); printf "  $(YELLOW)%-35s$(NC) %s\n", a[1], $$2}' | sort -u
	@echo ""
	@echo "Configuration:"
	@echo "  MONGODB_OPERATOR_VERSION: $(MONGODB_OPERATOR_VERSION)"
	@echo "  ISTIO_VERSION:            $(ISTIO_VERSION)"
	@echo "  MONGODB_HELM_REPO:        $(MONGODB_HELM_REPO)"
	@echo "  CLUSTERS:                 $(CLUSTERS)"
	@echo ""
	@echo "Modular Makefiles:"
	@echo "  makefiles/clusters.mk  - K3D cluster management"
	@echo "  makefiles/istio.mk     - Istio installation & configuration"
	@echo "  makefiles/mongodb.mk   - MongoDB operator & verification"
	@echo ""

.PHONY: local
local: check-prerequisites create-shared-network create-clusters install-istio install-eastwest-gateways create-remote-secrets configure-mesh-networks create-mongodb-namespaces create-rbac-resources install-mongodb-operator setup-ops-manager-cross-cluster-dns ## Create and configure all k3d clusters
	@echo "$(GREEN)✓ Multi-cluster setup complete!$(NC)"
	@echo ""
	@echo "Available clusters:"
	@k3d cluster list
	@echo ""
	@echo "To switch between clusters, use:"
	@echo "  kubectl config use-context k3d-$(CENTRAL_CLUSTER)"
	@echo "  kubectl config use-context k3d-$(MEMBER_CLUSTER1)"
	@echo "  kubectl config use-context k3d-$(MEMBER_CLUSTER2)"
	@echo ""
	@echo "$(GREEN)✓ Cross-cluster connectivity enabled via East-West Gateways$(NC)"
	@echo "  Services can be accessed across clusters using standard Kubernetes DNS names"

.PHONY: clean
clean: uninstall-mongodb-operator uninstall-istio delete-clusters clean-istio-certs clean-istio-download delete-shared-network ## Clean up all resources and delete clusters
	@echo "$(GREEN)✓ Cleanup complete$(NC)"

.PHONY: status
status: ## Show status of all clusters
	@echo "$(YELLOW)Cluster Status:$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo ""; \
		echo "$(GREEN)═══════════════════════════════════$(NC)"; \
		echo "$(GREEN)Cluster: $$cluster$(NC)"; \
		echo "$(GREEN)═══════════════════════════════════$(NC)"; \
		if k3d cluster list 2>/dev/null | grep -q "^$$cluster$$"; then \
			kubectl config use-context k3d-$$cluster 2>/dev/null; \
			echo "$(GREEN)✓ Cluster exists$(NC)"; \
			echo ""; \
			echo "Nodes:"; \
			kubectl get nodes 2>/dev/null || echo "$(RED)Failed to get nodes$(NC)"; \
			echo ""; \
			echo "Namespaces:"; \
			kubectl get namespaces 2>/dev/null | grep -E "(NAME|$(MONGODB_NAMESPACE)|istio-system)" || echo "$(RED)Failed to get namespaces$(NC)"; \
			echo ""; \
			if [ "$$cluster" = "$(CENTRAL_CLUSTER)" ]; then \
				echo "Helm Releases in $(MONGODB_NAMESPACE) (Central Cluster):"; \
				helm list -n $(MONGODB_NAMESPACE) 2>/dev/null || echo "$(YELLOW)No helm releases found$(NC)"; \
			else \
				echo "MongoDB Operator Status: $(YELLOW)Not installed on member clusters$(NC)"; \
			fi; \
		else \
			echo "$(RED)✗ Cluster does not exist$(NC)"; \
		fi; \
	done

.DEFAULT_GOAL := help

