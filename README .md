# Projeto K8s Deploy – Sistema de Mensagens (React + Flask + PostgreSQL)

## Autor

- Cauã Pablo – matrícula: *20232380036*

## Objetivo

Fazer o deploy completo de uma aplicação fullstack em um cluster Kubernetes (Kind)

## Arquitetura

```text
 Navegador ──► http://localhost
                    │
          ┌─────────▼──────────┐
          │  Ingress NGINX     │  (namespace ingress-nginx)
          └───┬────────────┬───┘
         /    │            │  /api
   ┌──────────▼───┐   ┌────▼──────────┐          namespace: app
   │ frontend (x2)│   │ backend (x2)  │
   │ React+nginx  │   │ Flask         │
   └──────────────┘   └────┬──────────┘
                           │ postgres.database.svc.cluster.local:5432
 ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ┼ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─
                     ┌─────▼──────┐   namespace: database
                     │ PostgreSQL │──► PVC postgres-pvc
                     │ StatefulSet│
                     └────────────┘
```

| Componente | Recurso | Namespace |
| --- | --- | --- |
| Frontend | Deployment (2 réplicas) + Service ClusterIP + ConfigMap | `app` |
| Backend | Deployment (2 réplicas) + Service ClusterIP + ConfigMap + Secret | `app` |
| PostgreSQL | StatefulSet + Service ClusterIP + PVC + Secret | `database` |
| Acesso externo | Ingress (`ingressClassName: nginx`) | `app` |

## Pré-requisitos

Docker, [Kind](https://kind.sigs.k8s.io/), `kubectl` e uma conta no Docker Hub.

## 0. (Opcional) Testar localmente com Docker Compose

```bash
docker compose up --build
# Frontend: http://localhost:3000    API: http://localhost:5000/api/mensagens
docker compose down
```

> &#91;image: image.png\]

## 1. Build e push das imagens (Docker Hub, repositório público)

As imagens usam o usuário `cauazera`:

```bash
docker login
docker build -t cauazera/k8s-backend:1.0  ./backend
docker build -t cauazera/k8s-frontend:1.0 ./frontend
docker push cauazera/k8s-backend:1.0
docker push cauazera/k8s-frontend:1.0
```

> &#91;image: image.png\]

## 2. Criar o cluster Kind e instalar o Ingress NGINX

```bash
kind create cluster --name k8s-projeto --config kind-config.yaml

kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml

kubectl wait --namespace ingress-nginx \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller \
  --timeout=180s
```

>

## 3. Aplicar os manifestos (nesta ordem)

```bash
kubectl apply -f namespace.yaml

# Banco de dados
kubectl apply -f database/secret.yaml
kubectl apply -f database/pvc.yaml
kubectl apply -f database/statefulset.yaml
kubectl rollout status statefulset/postgres -n database

# Backend
kubectl apply -f backend/configmap.yaml
kubectl apply -f backend/secret.yaml
kubectl apply -f backend/deployment.yaml

# Frontend
kubectl apply -f frontend/configmap.yaml
kubectl apply -f frontend/deployment.yaml

# Ingress
kubectl apply -f ingress/ingress.yaml
```

## 4. Verificar

```bash
kubectl get pods -A
kubectl get pvc -n database
kubectl get ingress -n app
```

> &#91;image: image.png\]

## Endereço de acesso

| Recurso | URL |
| --- | --- |
| Frontend | http://localhost/ |
| API | http://localhost/api/mensagens |

&#91;image: image.png\]

&#91;image: image.png\]

Teste rápido da API:

```bash
curl http://localhost/api/mensagens
curl -X POST http://localhost/api/mensagens -H "Content-Type: application/json" -d '{"texto":"teste"}'
curl http://localhost/api/mensagens
```

&#91;image: image.png\]

## Testes de persistência e alta disponibilidade

```bash
# Persistência: apagar o pod do banco e conferir que as mensagens continuam
curl http://localhost/api/mensagens
kubectl delete pod postgres-0 -n database
kubectl get pods -n database -w      # aguarde voltar a Running
curl http://localhost/api/mensagens

# Alta disponibilidade: apagar os pods do backend; a aplicação continua respondendo
kubectl get pods -n app -l app=backend
kubectl delete pod <nome-de-um-backend> -n app
curl http://localhost/api/mensagens
```

>

Reiniciar o cluster sem perder dados (os dados ficam no volume do nó Kind):

```bash
docker stop k8s-projeto-control-plane
docker start k8s-projeto-control-plane
```

> `kind delete cluster` apaga o nó e, junto, os dados do volume.

## Limpeza

```bash
kind delete cluster --name k8s-projeto
```

## Estrutura do repositório

```text
.
├── README.md
├── namespace.yaml
├── kind-config.yaml
├── docker-compose.yml
├── backend/    (código Flask + Dockerfile + deployment/configmap/secret)
├── frontend/   (código React + Dockerfile + deployment/configmap)
├── database/   (statefulset, pvc, secret)
└── ingress/    (ingress.yaml)
```
