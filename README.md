# Projeto K8s Deploy – Sistema de Mensagens (React + Flask + PostgreSQL)

## Integrantes da equipe

- Nome 1 – matrícula
- Nome 2 – matrícula

## Objetivo

Fazer o deploy completo de uma aplicação fullstack em um cluster Kubernetes (Kind), com:

- Alta disponibilidade (2 réplicas de frontend e de backend);
- Configuração via **ConfigMap** e **Secret**;
- Persistência de dados do PostgreSQL com **PVC**;
- Acesso externo via **Ingress NGINX** (`/` → frontend, `/api` → backend);
- Aplicação separada do banco em **namespaces diferentes**.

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
|---|---|---|
| Frontend | Deployment (2 réplicas) + Service ClusterIP + ConfigMap | `app` |
| Backend | Deployment (2 réplicas) + Service ClusterIP + ConfigMap + Secret | `app` |
| PostgreSQL | StatefulSet + Service ClusterIP + PVC + Secret | `database` |
| Acesso externo | Ingress (`ingressClassName: nginx`) | `app` |

Detalhes de configuração:

- **ConfigMap `backend-config`**: `DB_HOST`, `DB_PORT`, `DB_NAME`, `API_HOST`, `API_PORT`.
- **ConfigMap `frontend-config`**: `VITE_API_URL`.
- **Secret `postgres-secret`** (ns `database`): `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`.
- **Secret `backend-secret`** (ns `app`): `DB_USER`, `DB_PASSWORD`. Secrets não atravessam
  namespaces, por isso o backend tem o seu, com os mesmos valores do banco.
- **Probes** (bônus): readiness e liveness em todos os componentes.

### Alterações feitas no código original

- O Vite grava `VITE_API_URL` **na hora do build**, então um ConfigMap não teria efeito. O container
  do frontend agora gera um `env-config.js` ao iniciar (`frontend/docker-entrypoint.d/40-env-config.sh`),
  e o `App.jsx` lê esse valor. Assim a mesma imagem funciona em qualquer ambiente.
- `docker-compose.yml`: `VITE_API_URL` corrigido para `http://localhost:5000` (o navegador não
  enxerga o nome `backend`).

## Pré-requisitos

Docker, [Kind](https://kind.sigs.k8s.io/), `kubectl` e uma conta no Docker Hub.

## 0. (Opcional) Testar localmente com Docker Compose

```bash
docker compose up --build
# Frontend: http://localhost:3000    API: http://localhost:5000/api/mensagens
docker compose down
```

## 1. Build e push das imagens (Docker Hub, repositório público)

Troque `SEU_USUARIO_DOCKERHUB` pelo seu usuário:

```bash
docker login
docker build -t SEU_USUARIO_DOCKERHUB/k8s-backend:1.0  ./backend
docker build -t SEU_USUARIO_DOCKERHUB/k8s-frontend:1.0 ./frontend
docker push SEU_USUARIO_DOCKERHUB/k8s-backend:1.0
docker push SEU_USUARIO_DOCKERHUB/k8s-frontend:1.0
```

Depois edite o campo `image:` em `backend/deployment.yaml` e `frontend/deployment.yaml`
(ou use `sed -i 's/SEU_USUARIO_DOCKERHUB/seuusuario/' backend/deployment.yaml frontend/deployment.yaml`).
Confira no Docker Hub que os dois repositórios estão **públicos**.

## 2. Criar o cluster Kind e instalar o Ingress NGINX

```bash
kind create cluster --name k8s-projeto --config kind-config.yaml

kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml

kubectl wait --namespace ingress-nginx \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller \
  --timeout=180s
```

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
kubectl get pods -n app
kubectl get pods -n database
kubectl get pvc -n database
kubectl get ingress -n app
```

Esperado: 2 pods `frontend`, 2 pods `backend` e 1 pod `postgres-0`, todos `Running` e `READY`;
PVC `postgres-pvc` em `Bound`.

## Endereço de acesso

| Recurso | URL |
|---|---|
| Frontend | http://localhost/ |
| API | http://localhost/api/mensagens |

Teste rápido da API:

```bash
curl http://localhost/api/mensagens
curl -X POST http://localhost/api/mensagens -H "Content-Type: application/json" -d '{"texto":"teste"}'
```

## Testes de persistência e alta disponibilidade

```bash
# Persistência: apagar o pod do banco e conferir que as mensagens continuam
kubectl delete pod postgres-0 -n database
kubectl get pods -n database -w      # aguarde voltar a Running
curl http://localhost/api/mensagens

# Alta disponibilidade: apagar um pod do backend; a aplicação continua respondendo
kubectl delete pod -n app -l app=backend --wait=false
curl http://localhost/api/mensagens
```

Reiniciar o cluster sem perder dados (os dados ficam no volume do nó Kind):

```bash
docker stop k8s-projeto-control-plane
docker start k8s-projeto-control-plane
```

> `kind delete cluster` apaga o nó e, junto, os dados do volume.

## Problemas comuns

| Sintoma | Causa provável / solução |
|---|---|
| Pods em `ImagePullBackOff` | Usuário errado no `image:` ou repositório privado no Docker Hub |
| Backend `0/1 Running` | Banco ainda iniciando, ou credenciais diferentes entre os dois Secrets |
| `curl localhost` não responde | Cluster não foi criado com `kind-config.yaml`, ou o Ingress controller não está pronto |
| Frontend carrega mas lista não aparece | Confira `VITE_API_URL` no ConfigMap e o console do navegador (F12) |

```bash
kubectl logs -n app deploy/backend
kubectl describe pod -n app <nome-do-pod>
kubectl get events -n app --sort-by=.lastTimestamp
```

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
