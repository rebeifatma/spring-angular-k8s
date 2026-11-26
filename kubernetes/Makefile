# Raccourcis pour apprendre. Usage :  make template ENV=dev   |   make up ENV=dev   |   make down ENV=dev
ENV      ?= dev
NS       := basis-$(ENV)
CHART    := helm/basis
VALUES   := -f $(CHART)/values.yaml -f $(CHART)/values-$(ENV).yaml
TAG      ?= latest
EXTRA    ?=            # options Helm supplémentaires, ex: EXTRA="--set backend.replicas=2"

lint:            ## vérifie le chart
	helm lint $(CHART) $(VALUES) -f $(CHART)/ci-values.yaml

template:        ## affiche le YAML final généré (SANS cluster) : le meilleur outil pour comprendre Helm
	helm template basis $(CHART) -n $(NS) $(VALUES) -f $(CHART)/ci-values.yaml

up:              ## installe / met à jour dans le cluster courant (secrets bidon de values-dev.yaml)
	helm upgrade --install basis $(CHART) -n $(NS) --create-namespace $(VALUES) \
	  --set-string backend.image.tag=$(TAG) --set-string frontend.image.tag=$(TAG) $(EXTRA) --wait --timeout 10m

diff-live:       ## compare ce que Helm VEUT avec ce qui tourne (nécessite le plugin helm-diff)
	helm diff upgrade basis $(CHART) -n $(NS) $(VALUES) --set-string backend.image.tag=$(TAG) --set-string frontend.image.tag=$(TAG)

status:
	kubectl -n $(NS) get pods,svc,ingress,pvc,hpa

rollback:        ## revient à la révision précédente
	helm rollback basis -n $(NS)

down:            ## désinstalle (les PVC des StatefulSets sont CONSERVÉS volontairement)
	helm uninstall basis -n $(NS)

purge: down      ## supprime aussi les données (PVC) : irréversible
	kubectl -n $(NS) delete pvc --all
