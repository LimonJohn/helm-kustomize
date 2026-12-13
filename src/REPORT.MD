## Отчёт по проекту DO12_Helm
Выполнил: LimonJohn

## Содержание

- [Part 1. Развертывание приложения с помощью Kustomize](#part-1-развертывание-приложения-с-помощью-kustomize)
- [Part 2. Развертывание приложения с помощью Helm](#part-2-развертывание-приложения-с-помощью-helm)
- [Полезные команды (любая часть)](#полезные-команды-любая-часть)

## Part 1. Развертывание приложения с помощью Kustomize

### Подготовка

Кластер берётся готовым из проекта DO11 (k3s HA на трёх узлах, MetalLB, ingress-nginx,
локальный registry с образами сервисов). Кластер и провижининг не входят в этот репозиторий:
они лежат в отдельном репозитории `k3s-ha`. Здесь используется уже развёрнутый кластер.
Приложение деплоится в namespace `app`.

### 1. Получить набор виртуальных машин с развернутым кластером.

Кластер k3s уже развёрнут (из DO11):

```bash
kubectl get nodes -o wide
```

![p1-cluster](screenshots/p1-cluster.png)

### 2. Перенести манифесты из предыдущих блоков.

Манифесты приложения из DO11 лежат в `src/k8s/base/`:

```bash
tree src/k8s/base -L 1
```

![p1-manifests](screenshots/p1-manifests.png)

### 3. Установить kustomize на локальной машине.

```bash
sudo apt install -y kustomize
kustomize version
```

Сборка также доступна встроенной командой `kubectl kustomize` (без установки), но для отчёта
используется отдельный `kustomize`.

![p1-kustomize-version](screenshots/p1-kustomize-version.png)

### 4. Создать скелет проекта развертывания (base + overlays/production).

```
src/k8s/
├── base
│   ├── booking/{deployment,service}.yaml
│   ├── certificate.yaml
│   ├── gateway/{deployment,service}.yaml
│   ├── hotel/{deployment,service}.yaml
│   ├── ingress.yaml
│   ├── kustomization.yaml
│   ├── loyalty/{deployment,service}.yaml
│   ├── namespace.yaml
│   ├── payment/{deployment,service}.yaml
│   ├── postgres/{initdb-configmap,pv,pvc,service,statefulset}.yaml
│   ├── rabbitmq/{service,statefulset}.yaml
│   ├── report/{deployment,service}.yaml
│   └── session/{deployment,service}.yaml
├── kustomization.yaml
└── overlays
    └── production
        ├── configmap.yaml
        ├── kustomization.yaml
        ├── replicas-patch.yaml
        └── secret.yaml
```

(в `base` сервисы разложены по подпапкам — `<service>/deployment.yaml` + `service.yaml`;
`infra/` сюда не входит, это платформенные манифесты, не часть 4-го пункта)

![p1-tree](screenshots/p1-tree.png)

### 5. Написать базовые и оверлейные конфигурации.

**base** — ресурсы приложения, `postgres-initdb` ConfigMap, StatefulSet PostgreSQL и RabbitMQ,
7 deployment/service, Ingress и Certificate. `app-config` и Secret вынесены в overlay
(значения среды).

`base/kustomization.yaml`:
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - namespace.yaml
  - postgres/initdb-configmap.yaml
  - postgres/pv.yaml
  - postgres/pvc.yaml
  - postgres/service.yaml
  - postgres/statefulset.yaml
  - rabbitmq/service.yaml
  - rabbitmq/statefulset.yaml
  # ... 7 сервисов: session/hotel/booking/payment/loyalty/report/gateway (deployment + service)
  - certificate.yaml
  - ingress.yaml
```

**overlays/production** — добавляет ConfigMap/Secret, namespace и патч реплик:

`overlays/production/kustomization.yaml`:
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: app
resources:
  - ../../base
  - configmap.yaml
  - secret.yaml
patches:
  - path: replicas-patch.yaml
```

ConfigMap (`app-config`) содержит хосты/порты сервисов и Postgres/RabbitMQ; Secret
(`app-secret`) — `POSTGRES_USER/PASSWORD`, `RABBIT_MQ_USER/PASSWORD`, заготовки JWT-ключей.

### 6. Создать `replicas-patch.yaml` (gateway-service → 3 реплики).

`overlays/production/replicas-patch.yaml`:
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: gateway-service
  namespace: app
spec:
  replicas: 3
```

Патч ссылается на `gateway-service` в namespace `app` (иначе strategic merge не находит цель).

### 7. Собрать результирующий конфигурационный файл (overlays/production).

```bash
kustomize build src/k8s/overlays/production > production.yaml
kubectl apply -f production.yaml
```

В результате сборки: 7 Deployment, 2 StatefulSet (postgres, rabbitmq), 9 Service, 1 PV, 1 PVC,
1 Namespace, 1 Ingress, 1 Certificate, 2 ConfigMap, 1 Secret; `gateway-service` — `replicas: 3`. Отдельного PVC для RabbitMQ в собранном манифесте нет: его создаёт StatefulSet из `volumeClaimTemplates`.

```bash
kubectl get deploy,sts,svc,pvc -n app
```

![p1-build](screenshots/p1-build.png)
![p1-apply-get](screenshots/p1-apply-get.png)

### 8. Запустить функциональные тесты Postman.

Приложение доступно по `https://do11.realmi.jumpingcrab.com:8443` (ingress + wildcard-сертификат
из кластера DO11), поэтому newman запускается с control node:

```bash
API_HOST=https://do11.realmi.jumpingcrab.com USERS_PORT=8443 GATEWAY_PORT=8443 make test
```

Ожидаемый результат: 5 запросов, 0 ошибок.

![p1-newman](screenshots/p1-newman.png)

### Полезные команды (Part 1)

```bash
# Собрать итоговый манифест production
kustomize build src/k8s/overlays/production

# Собрать через корневой kustomization (тот же результат)
kustomize build src/k8s

# Применить и посмотреть результат
kubectl apply -f production.yaml
kubectl get deploy,sts,svc,pvc -n app

# Проверить число реплик gateway
kubectl get deploy gateway-service -n app
```

## Part 2. Развертывание приложения с помощью Helm

### Подготовка

Кластер — тот же (k3s из DO11), чарт строится на тех же манифестах, что и base в Part 1. Чтобы
начать с чистого листа, приложение Part 1 сносится полностью: удаляется namespace `app`
(Deployment, StatefulSet, Service, ConfigMap, Secret, PVC, Ingress, Certificate) и оставшийся
PV `postgres-pv`.

Тонкость с PV: у `postgres-pv` политика `Retain`, поэтому при удалении PVC/namespace сам объект
PV не удаляется, а переходит в статус `Released`. Новый PVC к `Released`-PV не привяжется
(зависнет `Pending`), поэтому PV удаляем вручную. Динамический том RabbitMQ (`Delete`) уходит
вместе с PVC автоматически.

```bash
kubectl delete namespace app
kubectl delete pv postgres-pv
kubectl get ns app
```

![p2-app-teardown](screenshots/p2-app-teardown.png)

### 1. Получить набор виртуальных машин с развернутым кластером.

Кластер k3s уже развёрнут (из DO11), kubeconfig на гипервизоре.

```bash
kubectl get nodes -o wide
```

![p2-cluster](screenshots/p2-cluster.png)

### 2. Перенести манифесты из предыдущих блоков.

Манифесты приложения из `src/k8s/base/` используются как основа для шаблонов чарта
(deployment/service, StatefulSet Postgres/RabbitMQ, ConfigMap/Secret, Ingress).

![p2-manifests](screenshots/p2-manifests.png)

### 3. Установить Helm и проверить подключение к кластеру.

```bash
helm version
kubectl cluster-info
helm list --all-namespaces
```

![p2-helm-version](screenshots/p2-helm-version.png)

### 4. Создать чарт командой `helm create`.

```bash
helm create src/helm/app
ls src/helm/app
```

`helm create` генерирует скелет чарта: `Chart.yaml`, `values.yaml`, `templates/`
(deployment/service/ingress, `_helpers.tpl`, `NOTES.txt`) и `charts/`.

![p2-chart-tree](screenshots/p2-chart-tree.png)

### 5. Отредактировать `values.yaml` и шаблоны (deployment, service, ingress).

`values.yaml` (эскиз):

```yaml
image:
  registry: 192.168.123.11:30500
  tag: do11

services:
  - { name: session-service, port: 8081 }
  - { name: hotel-service, port: 8082 }
  - { name: booking-service, port: 8083 }
  - { name: payment-service, port: 8084 }
  - { name: loyalty-service, port: 8085 }
  - { name: report-service, port: 8086 }
  - { name: gateway-service, port: 8087, replicas: 3 }

postgres: { user: postgres, password: postgres }
rabbitmq: { user: app, password: app }

ingress:
  host: do11.realmi.jumpingcrab.com
  tlsSecret: wildcard-realmi-tls
```

Шаблоны описывают Deployment и Service для каждого сервиса (через `range` по `.Values.services`),
плюс StatefulSet/Service для Postgres и RabbitMQ, ConfigMap, Secret, Ingress,
Certificate, PV и PVC.

### 6. Упаковать чарт командой `helm package`.

```bash
helm lint src/helm/app
helm package src/helm/app -d src/
ls src/*.tgz
```

![p2-package](screenshots/p2-package.png)

### 7. Развернуть чарт командой `helm install`.

```bash
helm install do12-app src/app-0.1.0.tgz -n app
helm install do12-app src/app-0.1.0.tgz -n app --create-namespace
```

Первая команда падает — namespace `app` снесён (см. «Подготовка»); вторая с `--create-namespace`
создаёт его и разворачивает чарт (на скриншоте видно, что первая не сработала). Произвольные
release-name (`do12-app`) и namespace (`app`).

![p2-install](screenshots/p2-install.png)

### 8. Проверить статус развернутого приложения (`kubectl get`).

```bash
kubectl get all -n app
helm status do12-app -n app
```

![p2-get](screenshots/p2-get.png)

### 9. Внести изменение в `values.yaml` и выполнить `helm upgrade`.

Изменяем, например, тег образа или число реплик gateway, затем:

```bash
helm upgrade do12-app src/helm/app -n app      # из каталога — возьмёт новый values.yaml
helm history do12-app -n app
```

Релиз получает новую ревизию; поды обновляются согласно новым значениям.

![p2-upgrade](screenshots/p2-upgrade.png)

Приложение поднято — проверка состояния:
```bash
kubectl get all -n app
```
![p2-upgrade-get](screenshots/p2-upgrade-get.png)

### 10. Запустить функциональные тесты Postman.

```bash
API_HOST=https://do11.realmi.jumpingcrab.com USERS_PORT=8443 GATEWAY_PORT=8443 make test
```

Ожидаемый результат: 5 запросов, 0 ошибок.

![p2-newman](screenshots/p2-newman.png)

### Проблемы и решения (Part 2)

При первом `helm install` Java-сервисы упали в `CrashLoopBackOff` (gateway был жив). Три
проблемы, найденные и исправленные по ходу:

1. **Нет `POSTGRES_DB` у сервисов.** JDBC-URL строится из `${POSTGRES_DB}`, а база у каждого
   сервиса своя (`users_db`, `hotels_db`, `reservations_db`, `payments_db`, `balances_db`,
   `statistics_db`). В общем ConfigMap её быть не может — это per-deployment env. Без неё в
   Postgres уходил литерал `${POSTGRES_DB}` (`database "${POSTGRES_DB}" does not exist`),
   Hibernate не поднимался. Исправлено: в `values.yaml` у каждого сервиса поле `db`, в шаблоне
   Deployment — `env POSTGRES_DB` (плюс `JAVA_TOOL_OPTIONS=-Xmx256m`). У gateway БД нет — поэтому
   он был жив, когда остальные падали.

2. **В чарте не было ресурса `Certificate`.** Ingress ссылается на секрет `wildcard-realmi-tls`,
   но создавать его было нечем → ingress-nginx отдавал дефолтный сертификат. Исправлено: добавлен
   `templates/certificate.yaml` (wildcard `*.realmi.jumpingcrab.com`, issuer `letsencrypt-prod`);
   cert-manager выпускает секрет через DNS-01 (acme-dns).

3. **`ddl-auto=create` в loyalty-service.** Каждый рестарт пересоздавал таблицу `balances` и
   терял уникальный индекс → повторные брони плодили дубли → `/api/v1/gateway/loyalty` отдавал
   500 (`NonUniqueResultException`). Исправлено: env `SPRING_JPA_HIBERNATE_DDL_AUTO=update` для
   loyalty (таблица и индекс переживают рестарт) + разовая нормализация `balances_db` (удаление
   дублей, уникальный индекс `balances_user_uid_key`).

После исправлений `helm upgrade` → все поды `Running`, `make test` — 5/5.

### Полезные команды (Part 2)

```bash
# Проверка и рендер чарта
helm lint src/helm/app
helm template do12-app src/helm/app

# Упаковка и установка
helm package src/helm/app -d src/
helm install do12-app src/app-0.1.0.tgz -n app --create-namespace

# Обновление и откат
helm upgrade do12-app src/helm/app -n app
helm history do12-app -n app
helm rollback do12-app 1 -n app

# Удаление релиза
helm uninstall do12-app -n app
```

## Полезные команды (любая часть)

### Kustomize

```bash
# Собрать оверлей
kustomize build src/k8s/overlays/production

# Дерево ресурсов и их количество
kustomize build src/k8s/overlays/production | grep -c '^kind:'

# Версия
kustomize version
```

### Kubernetes

```bash
# Состояние приложения
kubectl get all -n app
kubectl get pvc -n app

# Логи сервиса
kubectl logs deploy/gateway-service -n app
```
