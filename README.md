# Kustomize and Helm deployment for a seven-service application

[Русская версия](README.ru.md)

Two deployment paths for the same seven-service Java application on the k3s cluster from [`k3s-ha`](https://github.com/LimonJohn/k3s-ha): a Kustomize overlay and a Helm chart.

This repository contains the deployment packaging. Cluster provisioning and application source are in [`k3s-ha`](https://github.com/LimonJohn/k3s-ha) and are not duplicated here; platform values under `src/k8s/infra` are included for reference. The Postman collection is School 21 starter material; see [NOTICE](NOTICE).

## What it is

The application consists of seven Java services, PostgreSQL and RabbitMQ. Both deployment paths produce the same runtime topology:

- seven Deployments and Services;
- PostgreSQL StatefulSet with persistent storage;
- RabbitMQ StatefulSet with persistent storage;
- ConfigMap and Secret;
- Ingress with two routes;
- cert-manager Certificate for wildcard TLS.

The difference is how the manifests are produced and managed.

| | Kustomize | Helm |
|---|---|---|
| Entry point | `src/k8s/overlays/production` | `src/helm/app` |
| Parameters | Overlay patches, ConfigMap and Secret | `values.yaml` |
| Release history | No Helm release history; manifests are applied with `kubectl apply` | `helm history`, `helm rollback` |
| Gateway replicas | Patch to 3 | `services[].replicas` |
| Dependency init containers | Wait for PostgreSQL and RabbitMQ | Not included |
| Artifact | Rendered YAML | Packaged `.tgz` chart |

## Stack

| Layer | Components |
|---|---|
| Kubernetes | k3s cluster from `k3s-ha` |
| Kustomize path | Kustomize base, `production` overlay, replicas patch |
| Helm path | Helm 3 chart, `values.yaml`, templates, `_helpers.tpl` |
| Application | 7 Java services, PostgreSQL, RabbitMQ |
| Ingress | ingress-nginx, two routes |
| TLS | cert-manager, wildcard Certificate |
| Image source | Local registry from `k3s-ha` |
| Tests | newman/Postman e2e integration |

## Results

- Kustomize renders 7 Deployments, 2 StatefulSets, 9 Services, 1 PV, 1 PVC, 1 Namespace, 1 Ingress, 1 Certificate, 2 ConfigMaps and 1 Secret.
- Helm installs the same application, including PostgreSQL, RabbitMQ, Ingress and Certificate.
- Gateway runs with 3 replicas in both paths.
- `helm install` and `helm upgrade` are demonstrated; `helm history` is shown. The `helm rollback` command is included but not captured in screenshots.
- newman: 5 requests, 5 assertions, 0 failures.
- The Postman collection covers authentication, hotel catalogue, booking and loyalty. It does not cover payment, report endpoints or RabbitMQ statistics directly.

## Repository layout

```text
.
├── Makefile
├── .gitignore
├── LICENSE
├── NOTICE
├── scripts
│   └── newman.sh
└── src
    ├── helm
    │   └── app
    ├── k8s
    │   ├── base
    │   ├── infra
    │   ├── kustomization.yaml
    │   └── overlays
    │       └── production
    ├── screenshots
    ├── application_tests.postman_collection.json
    └── REPORT.MD
```

## Prerequisites

- A running k3s cluster from [`k3s-ha`](https://github.com/LimonJohn/k3s-ha), with MetalLB, ingress-nginx, cert-manager and the local registry.
- Images for the seven services in the local registry.
- kubectl.
- Kustomize, or `kubectl kustomize`.
- Helm 3.
- newman for the integration tests.
- A DNS name and acme-dns account for wildcard TLS.

## Kustomize path

Review the overlay before applying:

- `src/k8s/base` — application and data-store manifests;
- `src/k8s/overlays/production/configmap.yaml` — service endpoints and queue settings;
- `src/k8s/overlays/production/secret.yaml` — database, RabbitMQ and JWT placeholders;
- `src/k8s/overlays/production/replicas-patch.yaml` — gateway replicas.

Render and apply:

```bash
kustomize build src/k8s/overlays/production > production.yaml
kubectl apply -f production.yaml
```

Verify:

```bash
kubectl get deploy,sts,svc,pvc -n app
kubectl get certificate -n app
```

The rendered output includes 7 Deployments, 2 StatefulSets, 9 Services, 1 PV, 1 PVC, 1 Namespace, 1 Ingress, 1 Certificate, 2 ConfigMaps and 1 Secret. RabbitMQ has no standalone PVC in the rendered YAML: its StatefulSet uses `volumeClaimTemplates`, and Kubernetes creates `data-rabbitmq-0` at runtime.

## Helm path

Review `src/helm/app/values.yaml` before installing:

- image registry and tag;
- service names, ports and database names;
- gateway replicas;
- PostgreSQL and RabbitMQ credentials;
- ingress host and TLS secret;
- wildcard certificate DNS name.

Lint, render and package:

```bash
helm lint src/helm/app
helm template do12-app src/helm/app
helm package src/helm/app -d src/
```

`helm template` only prints rendered manifests to stdout; it does not modify the chart. Add `> rendered.yaml` if you want to save the output.

Install, upgrade and roll back:

```bash
helm install do12-app src/helm/app -n app --create-namespace
helm upgrade do12-app src/helm/app -n app
helm history do12-app -n app
helm rollback do12-app 1 -n app
```

Verify and remove:

```bash
kubectl get all -n app
helm status do12-app -n app
helm uninstall do12-app -n app
```

The chart does not create the namespace by itself; use `--create-namespace` or create it in advance.

## Tests

The Postman collection expects a host and separate service ports. For the ingress, set both ports to `8443`:

```bash
API_HOST=https://do11.example.com USERS_PORT=8443 GATEWAY_PORT=8443 make test
```

For local access, run two port-forwards and use the service ports:

```bash
kubectl port-forward svc/session-service 8081:8081 -n app
kubectl port-forward svc/gateway-service 8087:8087 -n app
API_HOST=http://localhost USERS_PORT=8081 GATEWAY_PORT=8087 make test
```

`scripts/newman.sh` works without Makefile and from any working directory:

```bash
API_HOST=https://do11.example.com USERS_PORT=8443 GATEWAY_PORT=8443 bash scripts/newman.sh
```

## What was implemented

Kustomize:

- base manifests for seven services, PostgreSQL, RabbitMQ, Ingress and Certificate;
- `production` overlay with namespace, ConfigMap, Secret and a replicas patch;
- gateway scaled to three replicas through a patch.

Helm:

- chart with templates for seven Deployments and Services generated from the `services` list;
- PostgreSQL StatefulSet, PVC, PV and Service;
- RabbitMQ StatefulSet with a volume claim template and Service;
- two ConfigMaps: `app-config` for endpoints and queue settings, and `postgres-initdb` for the database init script;
- Secret with database and RabbitMQ credentials;
- Ingress with `/api/v1/auth` and `/api/v1/gateway` routes;
- Certificate for wildcard TLS;
- `_helpers.tpl`, `NOTES.txt` and `.helmignore`;
- chart ready for `helm package`.

## Problems and solutions

| Problem | Cause | Fix |
|---|---|---|
| Java services crashed into `CrashLoopBackOff` after `helm install` | The shared ConfigMap did not contain a per-service `POSTGRES_DB`, so the JDBC URL used the literal `${POSTGRES_DB}` | Added a `db` field for each service in `values.yaml` and injected `POSTGRES_DB` per Deployment |
| Ingress served the default certificate | The chart had no `Certificate` resource, so the TLS secret was never created | Added `templates/certificate.yaml` for the wildcard certificate and ClusterIssuer |
| Loyalty service returned `NonUniqueResultException` after repeated test runs | According to the project report, `ddl-auto=create` recreated the table and lost the unique index, so duplicate balance rows appeared | Set `SPRING_JPA_HIBERNATE_DDL_AUTO=update` for loyalty and normalized the balances table |
| `helm install` failed when the namespace did not exist | The chart does not create a namespace | Use `--create-namespace` or create the namespace before installing |
| A reinstall could leave PostgreSQL waiting on `Pending` | The retained PV stayed in `Released` state after namespace deletion | Delete the old PV before reinstalling |

## Screenshots

| | |
|---|---|
| ![Cluster](src/screenshots/p1-cluster.png) | ![Kustomize version](src/screenshots/p1-kustomize-version.png) |
| ![Kustomize tree](src/screenshots/p1-tree.png) | ![Kustomize build](src/screenshots/p1-build.png) |
| ![Kustomize apply](src/screenshots/p1-apply-get.png) | ![Kustomize newman](src/screenshots/p1-newman.png) |
| ![Application teardown](src/screenshots/p2-app-teardown.png) | ![Helm version](src/screenshots/p2-helm-version.png) |
| ![Chart tree](src/screenshots/p2-chart-tree.png) | ![Chart package](src/screenshots/p2-package.png) |
| ![Helm install](src/screenshots/p2-install.png) | ![Helm get](src/screenshots/p2-get.png) |
| ![Helm upgrade](src/screenshots/p2-upgrade.png) | ![Helm upgrade get](src/screenshots/p2-upgrade-get.png) |
| ![Helm newman](src/screenshots/p2-newman.png) | |

## Limitations

- The cluster and application source are in [`k3s-ha`](https://github.com/LimonJohn/k3s-ha), not here.
- The chart and overlay reference a local registry, a specific domain and a cert-manager ClusterIssuer.
- Database and RabbitMQ credentials in `values.yaml` and `secret.yaml` are demo values; replace them before real use.
- The Helm chart does not template JWT keys; supply them separately for the application image or properties.
- The chart uses a fixed cluster-scoped PV name for PostgreSQL; installing multiple releases into different namespaces requires renaming it.
- The chart uses the mutable image tag `do11` with `IfNotPresent`; pin an immutable tag or digest for repeatable deployments.
- The lab has no HPA, PDB, backups or multi-node storage; PostgreSQL is pinned to `k3s-1`.
- This is a lab deployment, not a production setup.

## Documentation

Detailed build log with commands, errors and fixes: [`src/REPORT.MD`](src/REPORT.MD) (Russian).

## License

MIT for the original packaging code. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
