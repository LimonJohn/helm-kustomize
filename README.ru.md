# Развёртывание приложения из семи сервисов через Kustomize и Helm

[English version](README.md)

Два способа развернуть одно и то же Java-приложение из семи сервисов в кластере k3s из репозитория [`k3s-ha`](https://github.com/LimonJohn/k3s-ha): overlay Kustomize и Helm-чарт.

Здесь только упаковка для деплоя. Кластер, провижининг и исходники приложения лежат в [`k3s-ha`](https://github.com/LimonJohn/k3s-ha) и сюда не дублируются; платформенные values в `src/k8s/infra` включены для справки. Коллекция Postman — стартовый материал Школы 21; см. [NOTICE](NOTICE).

## Что это

Приложение состоит из семи Java-сервисов, PostgreSQL и RabbitMQ. Оба способа дают одинаковую runtime-топологию:

- семь Deployment и Service;
- StatefulSet PostgreSQL с постоянным хранилищем;
- StatefulSet RabbitMQ с постоянным хранилищем;
- ConfigMap и Secret;
- Ingress с двумя маршрутами;
- Certificate cert-manager для wildcard TLS.

Разница в том, как готовятся и сопровождаются манифесты.

| | Kustomize | Helm |
|---|---|---|
| Точка входа | `src/k8s/overlays/production` | `src/helm/app` |
| Параметры | Патчи overlay, ConfigMap и Secret | `values.yaml` |
| История релизов | Истории релизов Helm нет; манифесты применяются через `kubectl apply` | `helm history`, `helm rollback` |
| Реплики gateway | Патч до 3 | `services[].replicas` |
| Init-контейнеры ожидания | Ждут PostgreSQL и RabbitMQ | Не включены |
| Артефакт | Собранный YAML | Упакованный `.tgz`-чарт |

## Стек

| Уровень | Компоненты |
|---|---|
| Kubernetes | Кластер k3s из `k3s-ha` |
| Путь Kustomize | Base, overlay `production`, патч реплик |
| Путь Helm | Helm 3, `values.yaml`, шаблоны, `_helpers.tpl` |
| Приложение | 7 Java-сервисов, PostgreSQL, RabbitMQ |
| Ingress | ingress-nginx, два маршрута |
| TLS | cert-manager, wildcard Certificate |
| Источник образов | Локальный registry из `k3s-ha` |
| Тесты | newman/Postman, e2e-интеграция |

## Результаты

- Kustomize собирает 7 Deployment, 2 StatefulSet, 9 Service, 1 PV, 1 PVC, 1 Namespace, 1 Ingress, 1 Certificate, 2 ConfigMap и 1 Secret.
- Helm устанавливает то же приложение, включая PostgreSQL, RabbitMQ, Ingress и Certificate.
- Gateway работает с тремя репликами в обоих вариантах.
- `helm install` и `helm upgrade` показаны; `helm history` есть на скриншоте. Команда `helm rollback` описана, но на скриншотах не выполнена.
- newman: 5 запросов, 5 проверок, 0 ошибок.
- Коллекция Postman покрывает аутентификацию, каталог отелей, бронирование и программу лояльности.

## Структура репозитория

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

## Требования

- Работающий кластер k3s из [`k3s-ha`](https://github.com/LimonJohn/k3s-ha) с MetalLB, ingress-nginx, cert-manager и локальным registry.
- Образы семи сервисов в локальном registry.
- kubectl.
- Kustomize или `kubectl kustomize`.
- Helm 3.
- newman для интеграционных тестов.
- DNS-имя и аккаунт acme-dns для wildcard TLS.

## Путь Kustomize

Перед применением проверить overlay:

- `src/k8s/base` — манифесты приложения и хранилищ;
- `src/k8s/overlays/production/configmap.yaml` — адреса сервисов и настройки очереди;
- `src/k8s/overlays/production/secret.yaml` — заготовки для базы, RabbitMQ и JWT;
- `src/k8s/overlays/production/replicas-patch.yaml` — реплики gateway.

Собрать и применить:

```bash
kustomize build src/k8s/overlays/production > production.yaml
kubectl apply -f production.yaml
```

Проверить:

```bash
kubectl get deploy,sts,svc,pvc -n app
kubectl get certificate -n app
```

Собранный манифест содержит 7 Deployment, 2 StatefulSet, 9 Service, 1 PV, 1 PVC, 1 Namespace, 1 Ingress, 1 Certificate, 2 ConfigMap и 1 Secret. Отдельного PVC для RabbitMQ в собранном YAML нет: его StatefulSet использует `volumeClaimTemplates`, и Kubernetes создаёт `data-rabbitmq-0` в рантайме.

## Путь Helm

Перед установкой проверить `src/helm/app/values.yaml`:

- registry и тег образа;
- имена сервисов, порты и имена баз;
- реплики gateway;
- учётные данные PostgreSQL и RabbitMQ;
- host ingress и TLS-secret;
- DNS-имя wildcard-сертификата.

Проверить, отрендерить и упаковать:

```bash
helm lint src/helm/app
helm template do12-app src/helm/app
helm package src/helm/app -d src/
```

`helm template` только печатает отрендеренные манифесты в stdout и не меняет чарт. Если нужно сохранить вывод, добавьте `> rendered.yaml`.

Установить, обновить и откатить:

```bash
helm install do12-app src/helm/app -n app --create-namespace
helm history do12-app -n app
helm rollback do12-app 1 -n app
```

Проверить и удалить:

```bash
kubectl get all -n app
helm status do12-app -n app
helm uninstall do12-app -n app
```

Чарт не создаёт namespace сам; используйте `--create-namespace` или создайте namespace заранее.

## Тесты

Коллекция Postman ожидает host и отдельные порты сервисов. Для ingress оба порта — `8443`:

```bash
API_HOST=https://do11.example.com USERS_PORT=8443 GATEWAY_PORT=8443 make test
```

Для локального доступа запустите два port-forward и используйте порты сервисов:

```bash
kubectl port-forward svc/session-service 8081:8081 -n app
kubectl port-forward svc/gateway-service 8087:8087 -n app
API_HOST=http://localhost USERS_PORT=8081 GATEWAY_PORT=8087 make test
```

`scripts/newman.sh` работает без Makefile и из любого рабочего каталога:

```bash
API_HOST=https://do11.example.com USERS_PORT=8443 GATEWAY_PORT=8443 bash scripts/newman.sh
```

## Что реализовано

Kustomize:

- base-манифесты для семи сервисов, PostgreSQL, RabbitMQ, Ingress и Certificate;
- overlay `production` с namespace, ConfigMap, Secret и патчем реплик;
- gateway масштабируется до трёх реплик через патч.

Helm:

- чарт с шаблонами семи Deployment и Service, генерируемых из списка `services`;
- StatefulSet, PVC, PV и Service для PostgreSQL;
- StatefulSet с volume claim template и Service для RabbitMQ;
- два ConfigMap: `app-config` с адресами и настройками очереди и `postgres-initdb` со скриптом инициализации базы;
- Secret с учётными данными базы и RabbitMQ;
- Ingress с маршрутами `/api/v1/auth` и `/api/v1/gateway`;
- Certificate для wildcard TLS;
- `_helpers.tpl`, `NOTES.txt` и `.helmignore`;
- чарт, готовый к `helm package`.

## Проблемы и решения

| Проблема                                                                      | Причина                                                                                                                  | Решение                                                                                               |
| ----------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------- |
| Java-сервисы падали в `CrashLoopBackOff` после `helm install`                 | В общем ConfigMap не было `POSTGRES_DB` для каждого сервиса, поэтому JDBC URL использовал литерал `${POSTGRES_DB}`       | Добавить поле `db` для каждого сервиса в `values.yaml` и передавать `POSTGRES_DB` в каждый Deployment |
| Ingress отдавал сертификат по умолчанию                                       | В чарте не было ресурса `Certificate`, поэтому TLS-secret не создавался                                                  | Добавить `templates/certificate.yaml` для wildcard-сертификата и ClusterIssuer                        |
| Сервис лояльности возвращал `NonUniqueResultException` после повторных тестов | По отчёту проекта, `ddl-auto=create` пересоздавал таблицу и терял уникальный индекс, из-за чего появлялись дубли баланса | Включить `SPRING_JPA_HIBERNATE_DDL_AUTO=update` для loyalty и нормализовать таблицу балансов          |
| `helm install` падал, если namespace не существовал                           | Чарт не создаёт namespace                                                                                                | Использовать `--create-namespace` или создать namespace заранее                                       |
| После переустановки PostgreSQL мог остаться в `Pending`                       | Retained PV оставался в состоянии `Released` после удаления namespace                                                    | Удалить старый PV перед переустановкой                                                                |

## Скриншоты

| | |
|---|---|
| ![Кластер](src/screenshots/p1-cluster.png) | ![Версия Kustomize](src/screenshots/p1-kustomize-version.png) |
| ![Дерево Kustomize](src/screenshots/p1-tree.png) | ![Сборка Kustomize](src/screenshots/p1-build.png) |
| ![Применение Kustomize](src/screenshots/p1-apply-get.png) | ![newman после Kustomize](src/screenshots/p1-newman.png) |
| ![Удаление приложения](src/screenshots/p2-app-teardown.png) | ![Версия Helm](src/screenshots/p2-helm-version.png) |
| ![Дерево чарта](src/screenshots/p2-chart-tree.png) | ![Упаковка чарта](src/screenshots/p2-package.png) |
| ![Установка Helm](src/screenshots/p2-install.png) | ![Состояние после Helm](src/screenshots/p2-get.png) |
| ![Обновление Helm](src/screenshots/p2-upgrade.png) | ![Состояние после обновления](src/screenshots/p2-upgrade-get.png) |
| ![newman после Helm](src/screenshots/p2-newman.png) | |

## Ограничения

- Кластер и исходники приложения лежат в [`k3s-ha`](https://github.com/LimonJohn/k3s-ha), не здесь.
- Чарт и overlay ссылаются на локальный registry, конкретный домен и ClusterIssuer cert-manager.
- Учётные данные базы и RabbitMQ в `values.yaml` и `secret.yaml` — демонстрационные; перед реальным использованием их нужно заменить.
- Helm-чарт не шаблонизирует JWT-ключи; их нужно передать отдельно для образа или properties приложения.
- Чарт использует фиксированное cluster-scoped имя PV для PostgreSQL; для нескольких релизов в разных namespace его нужно переименовать.
- Чарт использует мутабельный тег образа `do11` с `IfNotPresent`; для повторяемых деплоев нужен неизменяемый тег или digest.
- В лаборатории нет HPA, PDB, бэкапов и распределённого хранилища; PostgreSQL закреплён за `k3s-1`.
- Это лабораторное развёртывание, не продакшен.

## Документация

Подробный журнал сборки с командами, ошибками и исправлениями: [`src/REPORT.MD`](src/REPORT.MD) (русский).

## Лицензия

MIT для оригинального кода упаковки. См. [LICENSE](LICENSE) и [NOTICE](NOTICE).
