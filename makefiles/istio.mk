# Istio Installation and Configuration
# ======================================

.PHONY: download-istio
download-istio: ## Download Istio if not already present
	@echo "$(YELLOW)Checking for Istio $(ISTIO_VERSION)...$(NC)"
	@if [ -d "istio-$(ISTIO_VERSION)" ]; then \
		echo "$(GREEN)✓ Istio $(ISTIO_VERSION) already exists, skipping download$(NC)"; \
	else \
		echo "$(YELLOW)Downloading Istio $(ISTIO_VERSION)...$(NC)"; \
		chmod +x downloadIstioCandidate.sh; \
		ISTIO_VERSION=$(ISTIO_VERSION) ./downloadIstioCandidate.sh; \
		echo "$(GREEN)✓ Istio $(ISTIO_VERSION) downloaded successfully$(NC)"; \
	fi

.PHONY: generate-istio-certs
generate-istio-certs: download-istio ## Generate root and intermediate CA certificates for Istio
	@echo "$(YELLOW)Generating Istio certificates for multi-cluster setup...$(NC)"
	@rm -rf certs-$(ISTIO_VERSION) && \
	mkdir -p certs-$(ISTIO_VERSION) && \
	cd certs-$(ISTIO_VERSION) && \
	echo "$(GREEN)Generating root CA...$(NC)" && \
	make -f ../istio-$(ISTIO_VERSION)/tools/certs/Makefile.selfsigned.mk root-ca && \
	echo "$(GREEN)Generating intermediate CAs for all clusters...$(NC)" && \
	make -f ../istio-$(ISTIO_VERSION)/tools/certs/Makefile.selfsigned.mk k3d-$(CENTRAL_CLUSTER)-cacerts && \
	make -f ../istio-$(ISTIO_VERSION)/tools/certs/Makefile.selfsigned.mk k3d-$(MEMBER_CLUSTER1)-cacerts && \
	make -f ../istio-$(ISTIO_VERSION)/tools/certs/Makefile.selfsigned.mk k3d-$(MEMBER_CLUSTER2)-cacerts
	@echo "$(GREEN)✓ Certificates generated in certs-$(ISTIO_VERSION)/$(NC)"

.PHONY: create-istio-secrets
create-istio-secrets: generate-istio-certs ## Create istio-system namespace and certificate secrets
	@echo "$(YELLOW)Creating istio-system namespaces and certificate secrets...$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo "$(GREEN)Creating secrets on $$cluster$(NC)"; \
		kubectl config use-context k3d-$$cluster; \
		kubectl create namespace istio-system --dry-run=client -o yaml | kubectl apply -f - && \
		kubectl label namespace istio-system pod-security.kubernetes.io/enforce=privileged --overwrite && \
		kubectl create secret generic cacerts -n istio-system \
			--from-file=certs-$(ISTIO_VERSION)/k3d-$$cluster/ca-cert.pem \
			--from-file=certs-$(ISTIO_VERSION)/k3d-$$cluster/ca-key.pem \
			--from-file=certs-$(ISTIO_VERSION)/root-cert.pem \
			--from-file=certs-$(ISTIO_VERSION)/k3d-$$cluster/cert-chain.pem \
			--dry-run=client -o yaml | kubectl apply -f -; \
	done
	@echo "$(GREEN)✓ Certificate secrets created$(NC)"

.PHONY: install-istio
install-istio: download-istio create-istio-secrets ## Install Istio on all clusters with multi-network configuration
	@echo "$(YELLOW)Installing Istio $(ISTIO_VERSION) on all clusters with multi-network configuration...$(NC)"
	@cd istio-$(ISTIO_VERSION) && \
	echo "$(GREEN)Installing Istio on $(CENTRAL_CLUSTER) (network1)$(NC)" && \
	bin/istioctl install -y --context=k3d-$(CENTRAL_CLUSTER) \
		--set profile=default \
		--set tag=$(ISTIO_VERSION) \
		--set meshConfig.defaultConfig.proxyMetadata.ISTIO_META_DNS_CAPTURE="true" \
		--set values.global.meshID=mesh1 \
		--set values.global.multiCluster.clusterName=$(CENTRAL_CLUSTER) \
		--set values.global.network=network1 && \
	echo "$(GREEN)Installing Istio on $(MEMBER_CLUSTER1) (network2)$(NC)" && \
	bin/istioctl install -y --context=k3d-$(MEMBER_CLUSTER1) \
		--set profile=default \
		--set tag=$(ISTIO_VERSION) \
		--set meshConfig.defaultConfig.proxyMetadata.ISTIO_META_DNS_CAPTURE="true" \
		--set values.global.meshID=mesh1 \
		--set values.global.multiCluster.clusterName=$(MEMBER_CLUSTER1) \
		--set values.global.network=network2 && \
	echo "$(GREEN)Installing Istio on $(MEMBER_CLUSTER2) (network3)$(NC)" && \
	bin/istioctl install -y --context=k3d-$(MEMBER_CLUSTER2) \
		--set profile=default \
		--set tag=$(ISTIO_VERSION) \
		--set meshConfig.defaultConfig.proxyMetadata.ISTIO_META_DNS_CAPTURE="true" \
		--set values.global.meshID=mesh1 \
		--set values.global.multiCluster.clusterName=$(MEMBER_CLUSTER2) \
		--set values.global.network=network3
	@echo "$(YELLOW)Labeling namespaces...$(NC)"
	@for cluster in $(CLUSTERS); do \
		kubectl config use-context k3d-$$cluster; \
		kubectl label namespace default istio-injection=enabled --overwrite; \
		kubectl label namespace istio-system istio-injection=disabled --overwrite; \
	done
	@echo "$(GREEN)✓ Istio $(ISTIO_VERSION) installed on all clusters with multi-network configuration$(NC)"

.PHONY: create-remote-secrets
create-remote-secrets: ## Create remote secrets for cross-cluster endpoint discovery
	@echo "$(YELLOW)Creating remote secrets for cross-cluster endpoint discovery...$(NC)"
	@echo "$(GREEN)Getting Docker internal IPs for API servers from k3d-multicluster network...$(NC)"
	@CENTRAL_IP=$$(docker inspect k3d-$(CENTRAL_CLUSTER)-server-0 | jq -r '.[0].NetworkSettings.Networks."k3d-multicluster".IPAddress') && \
	MEMBER1_IP=$$(docker inspect k3d-$(MEMBER_CLUSTER1)-server-0 | jq -r '.[0].NetworkSettings.Networks."k3d-multicluster".IPAddress') && \
	MEMBER2_IP=$$(docker inspect k3d-$(MEMBER_CLUSTER2)-server-0 | jq -r '.[0].NetworkSettings.Networks."k3d-multicluster".IPAddress') && \
	echo "  Central cluster API: $$CENTRAL_IP:6443" && \
	echo "  Member cluster 1 API: $$MEMBER1_IP:6443" && \
	echo "  Member cluster 2 API: $$MEMBER2_IP:6443" && \
	cd istio-$(ISTIO_VERSION) && \
	echo "" && \
	echo "$(GREEN)Creating remote secret for $(MEMBER_CLUSTER1)...$(NC)" && \
	bin/istioctl create-remote-secret \
		--context=k3d-$(MEMBER_CLUSTER1) \
		--name=$(MEMBER_CLUSTER1) \
		--server=https://$$MEMBER1_IP:6443 | \
		kubectl apply -f - --context=k3d-$(CENTRAL_CLUSTER) && \
	echo "" && \
	echo "$(GREEN)Creating remote secret for $(MEMBER_CLUSTER2)...$(NC)" && \
	bin/istioctl create-remote-secret \
		--context=k3d-$(MEMBER_CLUSTER2) \
		--name=$(MEMBER_CLUSTER2) \
		--server=https://$$MEMBER2_IP:6443 | \
		kubectl apply -f - --context=k3d-$(CENTRAL_CLUSTER) && \
	echo "" && \
	echo "$(GREEN)Creating remote secret for $(CENTRAL_CLUSTER) on $(MEMBER_CLUSTER1)...$(NC)" && \
	bin/istioctl create-remote-secret \
		--context=k3d-$(CENTRAL_CLUSTER) \
		--name=$(CENTRAL_CLUSTER) \
		--server=https://$$CENTRAL_IP:6443 | \
		kubectl apply -f - --context=k3d-$(MEMBER_CLUSTER1) && \
	echo "" && \
	echo "$(GREEN)Creating remote secret for $(CENTRAL_CLUSTER) on $(MEMBER_CLUSTER2)...$(NC)" && \
	bin/istioctl create-remote-secret \
		--context=k3d-$(CENTRAL_CLUSTER) \
		--name=$(CENTRAL_CLUSTER) \
		--server=https://$$CENTRAL_IP:6443 | \
		kubectl apply -f - --context=k3d-$(MEMBER_CLUSTER2) && \
	echo "" && \
	echo "$(GREEN)Creating remote secret for $(MEMBER_CLUSTER2) on $(MEMBER_CLUSTER1)...$(NC)" && \
	bin/istioctl create-remote-secret \
		--context=k3d-$(MEMBER_CLUSTER2) \
		--name=$(MEMBER_CLUSTER2) \
		--server=https://$$MEMBER2_IP:6443 | \
		kubectl apply -f - --context=k3d-$(MEMBER_CLUSTER1) && \
	echo "" && \
	echo "$(GREEN)Creating remote secret for $(MEMBER_CLUSTER1) on $(MEMBER_CLUSTER2)...$(NC)" && \
	bin/istioctl create-remote-secret \
		--context=k3d-$(MEMBER_CLUSTER1) \
		--name=$(MEMBER_CLUSTER1) \
		--server=https://$$MEMBER1_IP:6443 | \
		kubectl apply -f - --context=k3d-$(MEMBER_CLUSTER2)
	@echo "$(GREEN)✓ Remote secrets created for all clusters (including member-to-member)$(NC)"

.PHONY: install-eastwest-gateways
install-eastwest-gateways: ## Install East-West Gateways on all clusters for cross-network traffic
	@echo "$(YELLOW)Installing East-West Gateways on all clusters...$(NC)"
	@cd istio-$(ISTIO_VERSION) && \
	echo "$(GREEN)Installing East-West Gateway on $(CENTRAL_CLUSTER) (network1)...$(NC)" && \
	bin/istioctl manifest generate -f ../multi_cluster/tools/east-west-gateway-cluster1.yaml | \
		kubectl apply -f - --context=k3d-$(CENTRAL_CLUSTER) && \
	echo "$(GREEN)Installing East-West Gateway on $(MEMBER_CLUSTER1) (network2)...$(NC)" && \
	bin/istioctl manifest generate -f ../multi_cluster/tools/east-west-gateway-cluster2.yaml | \
		kubectl apply -f - --context=k3d-$(MEMBER_CLUSTER1) && \
	echo "$(GREEN)Installing East-West Gateway on $(MEMBER_CLUSTER2) (network3)...$(NC)" && \
	bin/istioctl manifest generate -f ../multi_cluster/tools/east-west-gateway-cluster3.yaml | \
		kubectl apply -f - --context=k3d-$(MEMBER_CLUSTER2)
	@echo "$(YELLOW)Waiting for East-West Gateway deployments to be ready...$(NC)"
	@kubectl rollout status deployment/istio-eastwestgateway -n istio-system --timeout=180s --context=k3d-$(CENTRAL_CLUSTER) || true
	@kubectl rollout status deployment/istio-eastwestgateway -n istio-system --timeout=180s --context=k3d-$(MEMBER_CLUSTER1) || true
	@kubectl rollout status deployment/istio-eastwestgateway -n istio-system --timeout=180s --context=k3d-$(MEMBER_CLUSTER2) || true
	@echo "$(GREEN)Applying Gateway resources to expose services...$(NC)"
	@for cluster in $(CLUSTERS); do \
		echo "  Creating cross-network-gateway on $$cluster..."; \
		cat <<-EOF | kubectl apply --context=k3d-$$cluster -f - ; \
		apiVersion: networking.istio.io/v1beta1
		kind: Gateway
		metadata:
		  name: cross-network-gateway
		  namespace: istio-system
		spec:
		  selector:
		    istio: eastwestgateway
		  servers:
		  - port:
		      number: 15443
		      name: tls
		      protocol: TLS
		    tls:
		      mode: AUTO_PASSTHROUGH
		    hosts:
		    - "*.local"
		EOF
	done
	@echo "$(GREEN)✓ East-West Gateways installed and configured on all clusters$(NC)"

.PHONY: configure-mesh-networks
configure-mesh-networks: ## Configure MeshNetworks for East-West Gateway routing
	@echo "$(YELLOW)Configuring MeshNetworks for East-West Gateway routing...$(NC)"
	@echo "$(GREEN)Getting East-West Gateway addresses and NodePorts...$(NC)"
	@MEMBER1_PORT=$$(kubectl get svc istio-eastwestgateway -n istio-system --context=k3d-$(MEMBER_CLUSTER1) -o jsonpath='{.spec.ports[?(@.name=="tls")].nodePort}') && \
	MEMBER2_PORT=$$(kubectl get svc istio-eastwestgateway -n istio-system --context=k3d-$(MEMBER_CLUSTER2) -o jsonpath='{.spec.ports[?(@.name=="tls")].nodePort}') && \
	CENTRAL_PORT=$$(kubectl get svc istio-eastwestgateway -n istio-system --context=k3d-$(CENTRAL_CLUSTER) -o jsonpath='{.spec.ports[?(@.name=="tls")].nodePort}') && \
	MEMBER1_IP=$$(docker inspect k3d-$(MEMBER_CLUSTER1)-server-0 | jq -r '.[0].NetworkSettings.Networks."k3d-multicluster".IPAddress') && \
	MEMBER2_IP=$$(docker inspect k3d-$(MEMBER_CLUSTER2)-server-0 | jq -r '.[0].NetworkSettings.Networks."k3d-multicluster".IPAddress') && \
	CENTRAL_IP=$$(docker inspect k3d-$(CENTRAL_CLUSTER)-server-0 | jq -r '.[0].NetworkSettings.Networks."k3d-multicluster".IPAddress') && \
	echo "  Central cluster gateway: $$CENTRAL_IP:$$CENTRAL_PORT" && \
	echo "  Member cluster 1 gateway: $$MEMBER1_IP:$$MEMBER1_PORT" && \
	echo "  Member cluster 2 gateway: $$MEMBER2_IP:$$MEMBER2_PORT" && \
	echo "" && \
	echo "$(GREEN)Configuring MeshNetworks on all clusters...$(NC)" && \
	for CLUSTER in $(CLUSTERS); do \
		echo "  Patching $$CLUSTER..." && \
		kubectl patch configmap istio -n istio-system --context=k3d-$$CLUSTER --type=merge -p "{\"data\":{\"meshNetworks\":\"networks:\\n  network1:\\n    endpoints:\\n    - fromRegistry: Kubernetes\\n    gateways:\\n    - address: $$CENTRAL_IP\\n      port: $$CENTRAL_PORT\\n  network2:\\n    endpoints:\\n    - fromRegistry: $(MEMBER_CLUSTER1)\\n    gateways:\\n    - address: $$MEMBER1_IP\\n      port: $$MEMBER1_PORT\\n  network3:\\n    endpoints:\\n    - fromRegistry: $(MEMBER_CLUSTER2)\\n    gateways:\\n    - address: $$MEMBER2_IP\\n      port: $$MEMBER2_PORT\\n\"}}"; \
	done
	@echo "$(YELLOW)Restarting istiod to pick up MeshNetworks configuration...$(NC)"
	@kubectl rollout restart deployment/istiod -n istio-system --context=k3d-$(CENTRAL_CLUSTER)
	@kubectl rollout restart deployment/istiod -n istio-system --context=k3d-$(MEMBER_CLUSTER1)
	@kubectl rollout restart deployment/istiod -n istio-system --context=k3d-$(MEMBER_CLUSTER2)
	@echo "$(YELLOW)Waiting for istiod to be ready...$(NC)"
	@kubectl rollout status deployment/istiod -n istio-system --context=k3d-$(CENTRAL_CLUSTER) --timeout=90s
	@kubectl rollout status deployment/istiod -n istio-system --context=k3d-$(MEMBER_CLUSTER1) --timeout=90s
	@kubectl rollout status deployment/istiod -n istio-system --context=k3d-$(MEMBER_CLUSTER2) --timeout=90s
	@echo "$(GREEN)✓ MeshNetworks configured on all clusters$(NC)"

.PHONY: configure-istio-multicluster
configure-istio-multicluster: create-remote-secrets ## Configure Istio for multi-cluster communication (calls create-remote-secrets)
	@echo "$(GREEN)✓ Multi-cluster configuration complete$(NC)"

.PHONY: uninstall-istio
uninstall-istio: ## Uninstall Istio from all clusters
	@echo "$(YELLOW)Uninstalling Istio from all clusters...$(NC)"
	@cd istio-$(ISTIO_VERSION) && \
	for cluster in $(CLUSTERS); do \
		echo "$(RED)Uninstalling Istio from $$cluster$(NC)"; \
		bin/istioctl uninstall --context=k3d-$$cluster -y --purge || true; \
	done
	@echo "$(GREEN)✓ Istio uninstalled from all clusters$(NC)"

.PHONY: clean-istio-certs
clean-istio-certs: ## Clean up generated Istio certificates
	@echo "$(YELLOW)Cleaning up Istio certificates...$(NC)"
	@rm -rf certs-$(ISTIO_VERSION)
	@echo "$(GREEN)✓ Istio certificates cleaned$(NC)"

.PHONY: clean-istio-download
clean-istio-download: ## Remove downloaded Istio directory
	@echo "$(YELLOW)Removing downloaded Istio $(ISTIO_VERSION)...$(NC)"
	@rm -rf istio-$(ISTIO_VERSION)
	@echo "$(GREEN)✓ Istio download directory removed$(NC)"
