# K3D Cluster Management
# ======================

.PHONY: check-prerequisites
check-prerequisites: ## Check if required tools are installed
	@echo "$(YELLOW)Checking prerequisites...$(NC)"
	@command -v k3d >/dev/null 2>&1 || { echo "$(RED)✗ k3d is not installed. Please install from https://k3d.io/$(NC)"; exit 1; }
	@command -v kubectl >/dev/null 2>&1 || { echo "$(RED)✗ kubectl is not installed. Please install from https://kubernetes.io/docs/tasks/tools/$(NC)"; exit 1; }
	@kubectl plugin list 2>/dev/null | grep -q 'kubectl-mongodb' || { echo "$(RED)✗ kubectl mongodb plugin is not installed. Please install from https://github.com/mongodb/mongodb-kubernetes-operator$(NC)"; exit 1; }
	@command -v helm >/dev/null 2>&1 || { echo "$(RED)✗ helm is not installed. Please install from https://helm.sh/docs/intro/install/$(NC)"; exit 1; }
	@command -v istioctl >/dev/null 2>&1 || { echo "$(RED)✗ istioctl is not installed. Please install from https://istio.io/latest/docs/setup/getting-started/$(NC)"; exit 1; }
	@echo "$(GREEN)✓ All prerequisites met$(NC)"

.PHONY: create-clusters
create-clusters: ## Create all k3d clusters with dedicated subnets for multi-cluster support
	@echo "$(YELLOW)Creating k3d clusters with dedicated subnets...$(NC)"
	@if k3d cluster list 2>/dev/null | grep -q "^$(CENTRAL_CLUSTER)$$"; then \
		echo "$(YELLOW)⚠ Cluster $(CENTRAL_CLUSTER) already exists, skipping...$(NC)"; \
	else \
		echo "$(GREEN)Creating cluster: $(CENTRAL_CLUSTER)$(NC)"; \
		CENTRAL_IP=$$(docker network inspect k3d-multicluster -f '{{(index .IPAM.Config 0).Gateway}}' | sed 's/\.[^.]*$$/\.2/') && \
		k3d cluster create $(CENTRAL_CLUSTER) \
			--servers 1 \
			--agents 1 \
			--network k3d-multicluster \
			--k3s-arg "--tls-san=$$CENTRAL_IP@server:0" || exit 1; \
	fi
	@if k3d cluster list 2>/dev/null | grep -q "^$(MEMBER_CLUSTER1)$$"; then \
		echo "$(YELLOW)⚠ Cluster $(MEMBER_CLUSTER1) already exists, skipping...$(NC)"; \
	else \
		echo "$(GREEN)Creating cluster: $(MEMBER_CLUSTER1)$(NC)"; \
		MEMBER1_IP=$$(docker network inspect k3d-multicluster -f '{{(index .IPAM.Config 0).Gateway}}' | sed 's/\.[^.]*$$/\.3/') && \
		k3d cluster create $(MEMBER_CLUSTER1) \
			--servers 1 \
			--agents 1 \
			--network k3d-multicluster \
			--k3s-arg "--tls-san=$$MEMBER1_IP@server:0" || exit 1; \
	fi
	@if k3d cluster list 2>/dev/null | grep -q "^$(MEMBER_CLUSTER2)$$"; then \
		echo "$(YELLOW)⚠ Cluster $(MEMBER_CLUSTER2) already exists, skipping...$(NC)"; \
		else \
		echo "$(GREEN)Creating cluster: $(MEMBER_CLUSTER2)$(NC)"; \
		MEMBER2_IP=$$(docker network inspect k3d-multicluster -f '{{(index .IPAM.Config 0).Gateway}}' | sed 's/\.[^.]*$$/\.4/') && \
		k3d cluster create $(MEMBER_CLUSTER2) \
			--servers 1 \
			--agents 1 \
			--network k3d-multicluster \
			--k3s-arg "--tls-san=$$MEMBER2_IP@server:0" || exit 1; \
	fi
	@echo "$(GREEN)✓ All clusters created on shared network$(NC)"

.PHONY: create-shared-network
create-shared-network: ## Create a shared network between all clusters
	@echo "$(YELLOW)Creating a shared network between all clusters...$(NC)"
	@docker network create k3d-multicluster || echo "$(YELLOW)Shared network already exists, skipping...$(NC)"
	@echo "$(GREEN)✓ Shared network created$(NC)"

.PHONY: connect-clusters-to-shared-network
connect-clusters-to-shared-network: create-shared-network ## Connect all clusters to the shared network
	@echo "$(YELLOW)Connecting all clusters to the shared network...$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo "$(GREEN)Connecting cluster: $$cluster to shared network$(NC)"; \
		docker network connect k3d-multicluster k3d-$$cluster-server-0; \
	done
	@echo "$(GREEN)✓ All clusters connected to shared network$(NC)"
	@echo "$(YELLOW)Note: This is required for multi-cluster communication between clusters$(NC)"

.PHONY: delete-shared-network
delete-shared-network: ## Delete the shared network between all clusters
	@echo "$(YELLOW)Deleting the shared network between all clusters...$(NC)"
	@docker network rm k3d-multicluster 2>/dev/null || echo "$(YELLOW)Shared network does not exist, skipping...$(NC)"
	@echo "$(GREEN)✓ Shared network deleted$(NC)"

.PHONY: delete-clusters
delete-clusters: ## Delete all k3d clusters
	@echo "$(YELLOW)Deleting k3d clusters...$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo "$(RED)Deleting cluster: $$cluster$(NC)"; \
		k3d cluster delete $$cluster 2>/dev/null || echo "$(YELLOW)⚠ Cluster $$cluster does not exist, skipping...$(NC)"; \
	done
	@echo "$(GREEN)✓ All clusters deleted$(NC)"

.PHONY: list-clusters
list-clusters: ## List all k3d clusters
	@echo "$(YELLOW)Available k3d clusters:$(NC)"
	@k3d cluster list



