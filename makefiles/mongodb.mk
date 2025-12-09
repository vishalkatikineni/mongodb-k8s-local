# MongoDB Operator and Verification
# ==================================

.PHONY: restart-mongodb-workloads
restart-mongodb-workloads: ## Restart MongoDB workloads to pick up new Istio sidecar configuration
	@echo "$(YELLOW)Restarting MongoDB workloads on all clusters...$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo "$(GREEN)Checking for MongoDB workloads on $$cluster$(NC)"; \
		kubectl config use-context k3d-$$cluster; \
		if kubectl get statefulsets -n $(MONGODB_NAMESPACE) 2>/dev/null | grep -q .; then \
			echo "  Restarting statefulsets in $(MONGODB_NAMESPACE) namespace..."; \
			kubectl rollout restart statefulset -n $(MONGODB_NAMESPACE); \
		else \
			echo "  $(YELLOW)No statefulsets found in $(MONGODB_NAMESPACE) namespace$(NC)"; \
		fi; \
		if kubectl get deployments -n $(MONGODB_NAMESPACE) 2>/dev/null | grep -q .; then \
			echo "  Restarting deployments in $(MONGODB_NAMESPACE) namespace..."; \
			kubectl rollout restart deployment -n $(MONGODB_NAMESPACE); \
		else \
			echo "  $(YELLOW)No deployments found in $(MONGODB_NAMESPACE) namespace$(NC)"; \
		fi; \
	done
	@echo "$(GREEN)✓ MongoDB workloads restarted on all clusters$(NC)"

.PHONY: create-mongodb-namespaces
create-mongodb-namespaces: ## Create mongodb namespace on all clusters
	@echo "$(YELLOW)Creating $(MONGODB_NAMESPACE) namespace on all clusters...$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo "$(GREEN)Creating namespace on $$cluster$(NC)"; \
		kubectl config use-context k3d-$$cluster; \
		kubectl create namespace $(MONGODB_NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -; \
		kubectl label namespace $(MONGODB_NAMESPACE) istio-injection=enabled --overwrite; \
	done
	@echo "$(GREEN)✓ $(MONGODB_NAMESPACE) namespace created on all clusters$(NC)"

.PHONY: create-rbac-resources
create-rbac-resources: create-mongodb-namespaces ## Create service account, role, rolebindings for multi-cluster setup
	@echo "$(YELLOW)Creating service account, role, rolebindings for multi-cluster setup...$(NC)"
	@for cluster in $(MEMBER_CLUSTERS); do \
		echo "$(GREEN)Creating service account, role, rolebindings on $$cluster$(NC)"; \
		kubectl config use-context k3d-$$cluster; \
		kubectl apply -f serviceaccount.yaml -n $(MONGODB_NAMESPACE); \
	done
	@echo "$(GREEN)✓ Service account, role, rolebindings created$(NC)"

.PHONY: verify-namespaces
verify-namespaces: ## Verify mongodb namespace exists on all clusters with proper labels
	@echo "$(YELLOW)Verifying $(MONGODB_NAMESPACE) namespace on all clusters...$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo ""; \
		echo "$(GREEN)Cluster: $$cluster$(NC)"; \
		kubectl config use-context k3d-$$cluster 2>/dev/null; \
		kubectl get namespace $(MONGODB_NAMESPACE) --show-labels 2>/dev/null || echo "$(RED)  ✗ Namespace not found$(NC)"; \
	done

.PHONY: add-mongodb-helm-repo
add-mongodb-helm-repo: ## Add MongoDB Helm repository
	@echo "$(YELLOW)Adding MongoDB Helm repository...$(NC)"
	@helm repo add mongodb $(MONGODB_HELM_REPO) 2>/dev/null || helm repo add mongodb $(MONGODB_HELM_REPO) --force-update
	@helm repo update
	@echo "$(GREEN)✓ MongoDB Helm repository added$(NC)"

.PHONY: create-member-list-configmap
create-member-list-configmap: ## Create member list ConfigMap for multi-cluster setup
	@echo "$(YELLOW)Creating member list ConfigMap on $(CENTRAL_CLUSTER)...$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER)
	@kubectl create configmap mongodb-kubernetes-operator-member-list \
		-n $(MONGODB_NAMESPACE) \
		--from-literal=k3d-$(MEMBER_CLUSTER1)="" \
		--from-literal=k3d-$(MEMBER_CLUSTER2)="" \
		--dry-run=client -o yaml | \
		kubectl label -f - multi-cluster=true --local --dry-run=client -o yaml | \
		kubectl apply -f -
	@echo "$(GREEN)✓ Member list ConfigMap created$(NC)"

.PHONY: setup-mck-multicluster
setup-mck-multicluster: ## Setup multi-cluster communication
	@echo "$(YELLOW)Setting up multi-cluster using kubectl mongodb plugin...$(NC)"
	@for cluster in $(CENTRAL_CLUSTER); do \
		echo "$(GREEN)Setting up multi-cluster communication on $$cluster$(NC)"; \
		kubectl config use-context k3d-$$cluster; \
		kubectl mongodb multicluster setup \
		--central-cluster="k3d-$$cluster" \
		--member-clusters="k3d-$(MEMBER_CLUSTER1),k3d-$(MEMBER_CLUSTER2)" \
		--member-cluster-namespace="$(MONGODB_NAMESPACE)" \
		--central-cluster-namespace="$(MONGODB_NAMESPACE)" \
		--cluster-scoped="true" \
		--create-service-account-secrets \
		--install-database-roles=true; \
		kubectl apply -f secret.yaml -n $(MONGODB_NAMESPACE); \
	done
	@echo "$(GREEN)✓ Multi-cluster setup using kubectl mongodb plugin complete$(NC)"
	@echo "$(YELLOW)Fixing MongoDB kubeconfig with correct internal IPs...$(NC)"
	@MEMBER1_IP=$$(docker inspect k3d-$(MEMBER_CLUSTER1)-server-0 | jq -r '.[0].NetworkSettings.Networks."k3d-multicluster".IPAddress') && \
	MEMBER2_IP=$$(docker inspect k3d-$(MEMBER_CLUSTER2)-server-0 | jq -r '.[0].NetworkSettings.Networks."k3d-multicluster".IPAddress') && \
	MEMBER1_PORT=$$(kubectl config view -ojsonpath="{.clusters[?(@.name=='k3d-$(MEMBER_CLUSTER1)')].cluster.server}" | sed 's/.*://') && \
	MEMBER2_PORT=$$(kubectl config view -ojsonpath="{.clusters[?(@.name=='k3d-$(MEMBER_CLUSTER2)')].cluster.server}" | sed 's/.*://') && \
	kubectl get secret mongodb-enterprise-operator-multi-cluster-kubeconfig -n $(MONGODB_NAMESPACE) -o jsonpath='{.data.kubeconfig}' | base64 -d | \
	sed "s|https://0.0.0.0:$$MEMBER1_PORT|https://$$MEMBER1_IP:6443|g" | \
	sed "s|https://0.0.0.0:$$MEMBER2_PORT|https://$$MEMBER2_IP:6443|g" | \
	base64 | tr -d '\n' > /tmp/fixed-kubeconfig.b64 && \
	kubectl patch secret mongodb-enterprise-operator-multi-cluster-kubeconfig -n $(MONGODB_NAMESPACE) --type='json' \
	-p='[{"op": "replace", "path": "/data/kubeconfig", "value":"'$$(cat /tmp/fixed-kubeconfig.b64)'"}]' && \
	rm /tmp/fixed-kubeconfig.b64
	@echo "$(GREEN)✓ MongoDB kubeconfig fixed with correct IPs$(NC)"

.PHONY: fix-mongodb-rbac
fix-mongodb-rbac: ## Fix missing RBAC permissions for MongoDB Operator
	@echo "$(YELLOW)Adding missing RBAC permissions for MongoDB CRDs...$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER)
	@echo "$(GREEN)Adding mongodbsearch permissions...$(NC)"
	@kubectl patch clusterrole $(MONGODB_RELEASE_NAME)-role --type=json -p='[{"op":"add","path":"/rules/-","value":{"apiGroups":["mongodb.com"],"resources":["mongodbsearch","mongodbsearch/finalizers","mongodbsearch/status"],"verbs":["*"]}}]' 2>/dev/null || echo "  Already exists"
	@echo "$(GREEN)Adding clustermongodbroles permissions...$(NC)"
	@kubectl patch clusterrole $(MONGODB_RELEASE_NAME)-role --type=json -p='[{"op":"add","path":"/rules/-","value":{"apiGroups":["mongodb.com"],"resources":["clustermongodbroles","clustermongodbroles/finalizers","clustermongodbroles/status"],"verbs":["*"]}}]' 2>/dev/null || echo "  Already exists"
	@echo "$(GREEN)Adding mongodbcommunity permissions...$(NC)"
	@kubectl patch clusterrole $(MONGODB_RELEASE_NAME)-role --type=json -p='[{"op":"add","path":"/rules/-","value":{"apiGroups":["mongodbcommunity.mongodb.com"],"resources":["mongodbcommunity","mongodbcommunity/finalizers","mongodbcommunity/status"],"verbs":["*"]}}]' 2>/dev/null || echo "  Already exists"
	@echo "$(GREEN)✓ RBAC permissions updated$(NC)"

.PHONY: install-mongodb-operator
install-mongodb-operator: add-mongodb-helm-repo create-member-list-configmap setup-mck-multicluster ## Install MongoDB Kubernetes Operator on central control cluster using Helm
	@echo "$(YELLOW)Installing MongoDB Kubernetes Operator v$(MONGODB_OPERATOR_VERSION) on central cluster using Helm...$(NC)"
	@echo "$(YELLOW)Cleaning ServiceAccount created by kubectl mongodb plugin...$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER)
	@kubectl delete serviceaccount $(MONGODB_RELEASE_NAME) -n $(MONGODB_NAMESPACE) --ignore-not-found=true 2>/dev/null || true
	@kubectl delete clusterrole $(MONGODB_RELEASE_NAME)-role $(MONGODB_RELEASE_NAME)-role-telemetry --ignore-not-found=true 2>/dev/null || true
	@kubectl delete clusterrolebinding $(MONGODB_RELEASE_NAME)-role-binding $(MONGODB_RELEASE_NAME)-telemetry-cluster-role-binding --ignore-not-found=true 2>/dev/null || true
	@echo "$(GREEN)Installing MongoDB Operator on $(CENTRAL_CLUSTER)$(NC)"
	@helm upgrade --install $(MONGODB_RELEASE_NAME) $(MONGODB_HELM_CHART) \
		--namespace $(MONGODB_NAMESPACE) \
		--set operator.name=$(MONGODB_RELEASE_NAME) \
		--set operator.namespace="$(MONGODB_NAMESPACE)" \
		--set operator.watchNamespace="$(MONGODB_NAMESPACE)" \
		--set "multiCluster.clusters={k3d-$(MEMBER_CLUSTER1),k3d-$(MEMBER_CLUSTER2)}" \
		--timeout 10m \
		--wait
	@echo "$(YELLOW)Adding missing RBAC permissions for MongoDB CRDs...$(NC)"
	@kubectl patch clusterrole $(MONGODB_RELEASE_NAME)-role --type=json -p='[{"op":"add","path":"/rules/-","value":{"apiGroups":["mongodb.com"],"resources":["mongodbsearch","mongodbsearch/finalizers","mongodbsearch/status"],"verbs":["*"]}}]' 2>/dev/null || echo "  mongodbsearch permissions already exist"
	@kubectl patch clusterrole $(MONGODB_RELEASE_NAME)-role --type=json -p='[{"op":"add","path":"/rules/-","value":{"apiGroups":["mongodb.com"],"resources":["clustermongodbroles","clustermongodbroles/finalizers","clustermongodbroles/status"],"verbs":["*"]}}]' 2>/dev/null || echo "  clustermongodbroles permissions already exist"
	@kubectl patch clusterrole $(MONGODB_RELEASE_NAME)-role --type=json -p='[{"op":"add","path":"/rules/-","value":{"apiGroups":["mongodbcommunity.mongodb.com"],"resources":["mongodbcommunity","mongodbcommunity/finalizers","mongodbcommunity/status"],"verbs":["*"]}}]' 2>/dev/null || echo "  mongodbcommunity permissions already exist"
	@echo "$(GREEN)✓ MongoDB Operator v$(MONGODB_OPERATOR_VERSION) installed on central cluster$(NC)"
	@echo "$(YELLOW)Note: Operator is only installed on $(CENTRAL_CLUSTER)$(NC)"

.PHONY: debug-operator
debug-operator: ## Debug MongoDB Operator installation issues
	@echo "$(YELLOW)Debugging MongoDB Operator on $(CENTRAL_CLUSTER)...$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER)
	@echo ""
	@echo "$(GREEN)Helm Release Status:$(NC)"
	@helm status $(MONGODB_RELEASE_NAME) -n $(MONGODB_NAMESPACE) || echo "$(RED)Release not found$(NC)"
	@echo ""
	@echo "$(GREEN)Pods in $(MONGODB_NAMESPACE) namespace:$(NC)"
	@kubectl get pods -n $(MONGODB_NAMESPACE) -o wide
	@echo ""
	@echo "$(GREEN)Service Accounts:$(NC)"
	@kubectl get serviceaccounts -n $(MONGODB_NAMESPACE)
	@echo ""
	@echo "$(GREEN)Roles and RoleBindings:$(NC)"
	@kubectl get roles,rolebindings,clusterroles,clusterrolebindings -n $(MONGODB_NAMESPACE) | grep mongodb || echo "No RBAC found"
	@echo ""
	@echo "$(GREEN)Recent Events:$(NC)"
	@kubectl get events -n $(MONGODB_NAMESPACE) --sort-by='.lastTimestamp' | tail -20
	@echo ""
	@echo "$(GREEN)Operator Logs (if available):$(NC)"
	@kubectl logs -n $(MONGODB_NAMESPACE) -l app.kubernetes.io/name=mongodb-kubernetes-operator --tail=50 2>/dev/null || \
	kubectl logs -n $(MONGODB_NAMESPACE) -l app.kubernetes.io/component=controller --tail=50 2>/dev/null || \
	echo "$(YELLOW)No operator pods found$(NC)"

.PHONY: rollback-mongodb-operator
rollback-mongodb-operator: ## Rollback MongoDB Operator to previous revision
	@echo "$(YELLOW)Rolling back MongoDB Operator on $(CENTRAL_CLUSTER)...$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER)
	@helm rollback $(MONGODB_RELEASE_NAME) --namespace $(MONGODB_NAMESPACE) || echo "$(RED)Rollback failed$(NC)"
	@echo "$(GREEN)✓ Rollback complete$(NC)"

.PHONY: clean-mongodb-resources
clean-mongodb-resources: ## Clean up MongoDB ConfigMaps and Secrets
	@echo "$(YELLOW)Cleaning up MongoDB resources from $(CENTRAL_CLUSTER)...$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER) 2>/dev/null || true
	@kubectl delete configmap mongodb-kubernetes-operator-member-list -n $(MONGODB_NAMESPACE) 2>/dev/null || echo "$(YELLOW)⚠ ConfigMap not found$(NC)"
	@echo "$(GREEN)✓ MongoDB resources cleaned$(NC)"

.PHONY: uninstall-mongodb-operator
uninstall-mongodb-operator: ## Uninstall MongoDB Kubernetes Operator from central control cluster
	@echo "$(YELLOW)Uninstalling MongoDB Kubernetes Operator from central cluster...$(NC)"
	@if k3d cluster list 2>/dev/null | grep -q "^$(CENTRAL_CLUSTER)$$"; then \
		echo "$(RED)Uninstalling MongoDB Operator from $(CENTRAL_CLUSTER)$(NC)"; \
		kubectl config use-context k3d-$(CENTRAL_CLUSTER) 2>/dev/null; \
		helm uninstall $(MONGODB_RELEASE_NAME) --namespace $(MONGODB_NAMESPACE) 2>/dev/null || echo "$(YELLOW)⚠ Release not found, skipping...$(NC)"; \
	else \
		echo "$(YELLOW)⚠ Central cluster $(CENTRAL_CLUSTER) does not exist, skipping...$(NC)"; \
	fi
	@echo "$(GREEN)✓ MongoDB Operator uninstalled from central cluster$(NC)"

.PHONY: verify-installation
verify-installation: ## Verify the installation on all clusters
	@echo "$(YELLOW)Verifying installation...$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo ""; \
		echo "$(GREEN)Cluster: $$cluster$(NC)"; \
		kubectl config use-context k3d-$$cluster; \
		echo "  Nodes:"; \
		kubectl get nodes; \
		echo "  Istio pods:"; \
		kubectl get pods -n istio-system; \
		echo "  MongoDB namespace:"; \
		kubectl get namespace $(MONGODB_NAMESPACE); \
		if [ "$$cluster" = "$(CENTRAL_CLUSTER)" ]; then \
			echo "  MongoDB Operator (Central Cluster):"; \
			kubectl get pods -n $(MONGODB_NAMESPACE); \
		else \
			echo "  MongoDB Operator: $(YELLOW)Not installed on member clusters$(NC)"; \
		fi; \
	done

.PHONY: setup-ops-manager-cross-cluster-dns
setup-ops-manager-cross-cluster-dns: ## Configure Ops Manager service for cross-cluster DNS resolution
	@echo "$(YELLOW)Configuring Ops Manager cross-cluster DNS resolution...$(NC)"
	@echo ""
	@echo "$(GREEN)Step 1: Creating om-svc-clusterip service in central cluster$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER)
	@kubectl apply -f ops-manager/om-svc-clusterip.yaml --context=k3d-$(CENTRAL_CLUSTER)
	@echo "  $(GREEN)✓ om-svc-clusterip created in $(CENTRAL_CLUSTER)$(NC)"
	@echo ""
	@echo "$(GREEN)Step 2: Creating om-svc proxy configuration in member clusters$(NC)"
	@kubectl config use-context k3d-$(MEMBER_CLUSTER1)
	@kubectl apply -f ops-manager/om-svc-complete.yaml --context=k3d-$(MEMBER_CLUSTER1)
	@echo "  $(GREEN)✓ om-svc configured in $(MEMBER_CLUSTER1)$(NC)"
	@kubectl config use-context k3d-$(MEMBER_CLUSTER2)
	@kubectl apply -f ops-manager/om-svc-complete.yaml --context=k3d-$(MEMBER_CLUSTER2)
	@echo "  $(GREEN)✓ om-svc configured in $(MEMBER_CLUSTER2)$(NC)"
	@echo ""
	@echo "$(GREEN)Step 3: Waiting for Istio configuration to propagate...$(NC)"
	@sleep 5
	@echo ""
	@echo "$(YELLOW)═══════════════════════════════════════════════════════════$(NC)"
	@echo "$(GREEN)✓ Ops Manager cross-cluster DNS configured!$(NC)"
	@echo ""
	@echo "$(YELLOW)What was configured:$(NC)"
	@echo "  • Central Cluster: om-svc-clusterip service (ClusterIP)"
	@echo "  • Member Clusters: om-svc + ServiceEntry for routing"
	@echo "  • MongoDB agents can now resolve om-svc.mongodb.svc.cluster.local"
	@echo "  • Traffic routes through East-West Gateway with mTLS"
	@echo ""
	@echo "$(YELLOW)Note: If MongoDB pods exist, restart them to clear DNS cache:$(NC)"
	@echo "  make restart-mongodb-workloads"
	@echo "$(YELLOW)═══════════════════════════════════════════════════════════$(NC)"

.PHONY: verify-ops-manager-dns
verify-ops-manager-dns: ## Verify Ops Manager DNS resolution from member clusters
	@echo "$(YELLOW)Verifying Ops Manager DNS resolution from member clusters...$(NC)"
	@echo ""
	@echo "$(GREEN)Step 1: Checking om-svc-clusterip in central cluster$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER)
	@kubectl get svc om-svc-clusterip -n $(MONGODB_NAMESPACE) -o wide 2>/dev/null || echo "  $(RED)✗ om-svc-clusterip not found$(NC)"
	@echo ""
	@echo "$(GREEN)Step 2: Checking om-svc in member clusters$(NC)"
	@kubectl config use-context k3d-$(MEMBER_CLUSTER1)
	@kubectl get svc om-svc -n $(MONGODB_NAMESPACE) -o wide 2>/dev/null || echo "  $(RED)✗ om-svc not found in $(MEMBER_CLUSTER1)$(NC)"
	@kubectl get serviceentry om-svc-routing -n $(MONGODB_NAMESPACE) 2>/dev/null && echo "  $(GREEN)✓ ServiceEntry found in $(MEMBER_CLUSTER1)$(NC)" || echo "  $(RED)✗ ServiceEntry not found$(NC)"
	@kubectl config use-context k3d-$(MEMBER_CLUSTER2)
	@kubectl get svc om-svc -n $(MONGODB_NAMESPACE) -o wide 2>/dev/null || echo "  $(RED)✗ om-svc not found in $(MEMBER_CLUSTER2)$(NC)"
	@kubectl get serviceentry om-svc-routing -n $(MONGODB_NAMESPACE) 2>/dev/null && echo "  $(GREEN)✓ ServiceEntry found in $(MEMBER_CLUSTER2)$(NC)" || echo "  $(RED)✗ ServiceEntry not found$(NC)"
	@echo ""
	@echo "$(GREEN)Step 3: Testing DNS resolution from member cluster$(NC)"
	@kubectl config use-context k3d-$(MEMBER_CLUSTER1)
	@kubectl run dns-test --image=busybox --restart=Never -n $(MONGODB_NAMESPACE) -- sleep 3600 2>/dev/null || echo "  $(YELLOW)Pod may already exist$(NC)"
	@echo "  Waiting for test pod..."
	@sleep 5
	@kubectl exec dns-test -n $(MONGODB_NAMESPACE) -- nslookup om-svc.mongodb.svc.cluster.local 2>/dev/null && \
		echo "  $(GREEN)✓ DNS resolution successful$(NC)" || \
		echo "  $(RED)✗ DNS resolution failed$(NC)"
	@kubectl delete pod dns-test -n $(MONGODB_NAMESPACE) 2>/dev/null || true
	@echo ""
	@echo "$(GREEN)✓ Verification complete$(NC)"

.PHONY: clean-ops-manager-cross-cluster-dns
clean-ops-manager-cross-cluster-dns: ## Remove Ops Manager cross-cluster DNS configuration
	@echo "$(YELLOW)Removing Ops Manager cross-cluster DNS configuration...$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER) 2>/dev/null
	@kubectl delete svc om-svc-clusterip -n $(MONGODB_NAMESPACE) 2>/dev/null || echo "  $(YELLOW)om-svc-clusterip not found in central cluster$(NC)"
	@kubectl config use-context k3d-$(MEMBER_CLUSTER1) 2>/dev/null
	@kubectl delete svc om-svc -n $(MONGODB_NAMESPACE) 2>/dev/null || echo "  $(YELLOW)om-svc not found in $(MEMBER_CLUSTER1)$(NC)"
	@kubectl delete serviceentry om-svc-routing -n $(MONGODB_NAMESPACE) 2>/dev/null || echo "  $(YELLOW)ServiceEntry not found in $(MEMBER_CLUSTER1)$(NC)"
	@kubectl config use-context k3d-$(MEMBER_CLUSTER2) 2>/dev/null
	@kubectl delete svc om-svc -n $(MONGODB_NAMESPACE) 2>/dev/null || echo "  $(YELLOW)om-svc not found in $(MEMBER_CLUSTER2)$(NC)"
	@kubectl delete serviceentry om-svc-routing -n $(MONGODB_NAMESPACE) 2>/dev/null || echo "  $(YELLOW)ServiceEntry not found in $(MEMBER_CLUSTER2)$(NC)"
	@echo "$(GREEN)✓ Ops Manager cross-cluster DNS configuration removed$(NC)"

.PHONY: verify-cross-cluster-connectivity
verify-cross-cluster-connectivity: ## Verify cross-cluster service connectivity via East-West Gateways
	@echo "$(YELLOW)Verifying cross-cluster connectivity via East-West Gateways...$(NC)"
	@echo "$(GREEN)Deploying test pod with netcat on $(CENTRAL_CLUSTER)...$(NC)"
	@kubectl config use-context k3d-$(CENTRAL_CLUSTER)
	@kubectl run netcat-test --image=busybox:latest --labels=app=netcat-test \
		--command -- /bin/sh -c "while true; do sleep 3600; done" \
		--context=k3d-$(CENTRAL_CLUSTER) 2>/dev/null || echo "$(YELLOW)Pod may already exist$(NC)"
	@echo "$(YELLOW)Waiting for test pod to be ready...$(NC)"
	@kubectl wait --for=condition=ready pod/netcat-test --timeout=60s --context=k3d-$(CENTRAL_CLUSTER) 2>/dev/null || true
	@sleep 10
	@echo ""
	@echo "$(GREEN)Testing connectivity from $(CENTRAL_CLUSTER) to services in $(MEMBER_CLUSTER1):$(NC)"
	@echo ""
	@echo "$(YELLOW)Services in $(MEMBER_CLUSTER1):$(NC)"
	@kubectl config use-context k3d-$(MEMBER_CLUSTER1) 2>/dev/null
	@kubectl get svc -n $(MONGODB_NAMESPACE) -o wide 2>/dev/null || echo "    No services found"
	@echo ""
	@echo "$(GREEN)Testing TCP connectivity to MongoDB services (port 27017):$(NC)"
	@for svc in om-db-0-0-svc om-db-0-1-svc om-db-0-2-svc; do \
		echo "$(YELLOW)Testing $$svc.$(MONGODB_NAMESPACE).svc.cluster.local:27017...$(NC)"; \
		kubectl exec netcat-test --context=k3d-$(CENTRAL_CLUSTER) -c netcat-test -- \
			timeout -t 5 nc -zv $$svc.$(MONGODB_NAMESPACE).svc.cluster.local 27017 2>&1 | grep -q "open" && \
			echo "  $(GREEN)✓ TCP port 27017 is open$(NC)" || \
			echo "  $(YELLOW)✗ TCP connection failed (Istio routing may be blocking MongoDB protocol)$(NC)"; \
	done
	@echo ""
	@echo "$(YELLOW)═══════════════════════════════════════════════════════════$(NC)"
	@echo "$(GREEN)✓ Cross-cluster connectivity test complete!$(NC)"
	@echo "$(YELLOW)Note: TCP connectivity success doesn't guarantee MongoDB protocol will work$(NC)"
	@echo "$(YELLOW)Traffic is routed through East-West Gateways$(NC)"
	@echo "$(YELLOW)═══════════════════════════════════════════════════════════$(NC)"
	@echo ""
	@echo "$(GREEN)Cleaning up test pod...$(NC)"
	@kubectl delete pod netcat-test --context=k3d-$(CENTRAL_CLUSTER) 2>/dev/null || true
	@echo "$(GREEN)✓ Verification complete$(NC)"

