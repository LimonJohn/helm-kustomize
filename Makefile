.PHONY: test kustomize helm-lint helm-template

test:
	bash scripts/newman.sh

kustomize:
	kustomize build src/k8s/overlays/production

helm-lint:
	helm lint src/helm/app

helm-template:
	helm template do12-app src/helm/app
