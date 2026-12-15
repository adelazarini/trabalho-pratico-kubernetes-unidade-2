# Guess Game no Kubernetes (K3D + Helm)

Aplicação Guess Game (backend em Python/Flask, frontend em React servido via NGINX e banco PostgreSQL) implantada em **Kubernetes** com **K3D** e **Helm Charts**, mantendo o código-fonte original da aplicação intacto.

## Acesso à Aplicação

Seguindo as instruções de instalação abaixo, o sistema fica disponível diretamente em:

- **URL do Frontend:** **http://localhost:8080**
- **Rotas da aplicação:** `/` (Home), `/maker` (criar partida) e `/breaker` (adivinhar senha)
- **Healthcheck (via proxy NGINX):** `http://localhost:8080/health`

> As imagens da aplicação estão disponíveis no Docker Hub (`adelazarini/guess-backend:1.0.0` e `adelazarini/guess-web:1.0.0`) com suporte multi-arquitetura (`linux/amd64` e `linux/arm64`), prontas para execução direta sem necessidade de build local.

---

## Arquitetura e Componentes Instalados

```text
  Navegador
      │
      ▼  (:8080 mapeada no k3d -> NodePort 30080, ou port-forward -> :80)
  Service: guess-game-web (NodePort 80:30080)
      │
      ▼
  Deployment: guess-game-web (2 réplicas - NGINX + build estático React)
      │  └─ ConfigMap: guess-game-web-nginx-config (/etc/nginx/conf.d/default.conf)
      │
      ├──► arquivos estáticos React (/)
      └──► proxy reverso (/create, /guess/, /health)
               │
               ▼
           Service: guess-game-backend (ClusterIP :5000)
               │  (balanceamento de carga via kube-proxy)
               ▼
           Deployment: guess-game-backend (2 a 5 réplicas via HPA)
               │  ├─ initContainer: wait-for-postgres (pg_isready)
               │  └─ HPA: autoscaling/v2 (CPU > 50% -> escala de 2 até 5 pods)
               │
               ▼
           Service: guess-game-postgres (ClusterIP :5432)
               │
               ▼
           StatefulSet: guess-game-postgres (1 réplica - postgres:16-alpine)
               ├─ Secret: guess-game-postgres-secret (usuário, senha, banco)
               └─ PVC: pgdata-guess-game-postgres-0 (1Gi, StorageClass padrão local-path)
```

### Descrição Detalhada dos Objetos Kubernetes

| Componente | Tipo Kubernetes | Imagem / Origem | Descrição e Responsabilidade |
|---|---|---|---|
| `guess-game` | `Namespace` | — | Isola logicamente todos os objetos da aplicação no cluster. |
| `guess-game-postgres-secret` | `Secret` | — | Armazena de forma desacoplada `POSTGRES_USER`, `POSTGRES_PASSWORD` e `POSTGRES_DB`, injetados via `secretKeyRef` no banco e no backend. |
| `guess-game-postgres` | `Service` (`ClusterIP`) | — | Expõe o banco na porta interna `5432` com DNS estável dentro do cluster. |
| `guess-game-postgres` | `StatefulSet` | `postgres:16-alpine` | Executa o PostgreSQL com identidade estável (`guess-game-postgres-0`), `PGDATA=/var/lib/postgresql/data/pgdata` e probes (`readinessProbe`/`livenessProbe`) usando `pg_isready`. |
| `pgdata-guess-game-postgres-0` | `PersistentVolumeClaim` | `local-path` (`1Gi`) | Garante persistência dos jogos em disco mesmo se o Pod do Postgres for recriado ou atualizado. |
| `guess-game-backend` | `Service` (`ClusterIP`) | — | Expõe a API Flask na porta `5000` e distribui as requisições recebidas do NGINX entre todos os Pods `Ready` do backend. |
| `guess-game-backend` | `Deployment` | `adelazarini/guess-backend:1.0.0` | API Python/Flask. Inclui `initContainer` (`wait-for-postgres`) para aguardar o banco aceitar conexões antes de subir o Flask, `readinessProbe`/`livenessProbe` em `/health` e `resources` (`100m` CPU request / `250m` limit) para o HPA. |
| `guess-game-backend` | `HorizontalPodAutoscaler` (`autoscaling/v2`) | — | Monitora CPU via `metrics-server` (nativo do K3s/K3D) e escala o backend automaticamente entre **2** (`minReplicas`) e **5** (`maxReplicas`) quando o uso médio ultrapassa **50%** do CPU solicitado. |
| `guess-game-web-nginx-config` | `ConfigMap` | — | Injeta `/etc/nginx/conf.d/default.conf` no container NGINX encaminhando `/create`, `/guess/` e `/health` para o `Service` `guess-game-backend:5000`. |
| `guess-game-web` | `Deployment` | `adelazarini/guess-web:1.0.0` | 2 réplicas de NGINX servindo o build estático do React (`REACT_APP_BACKEND_URL=""`, chamadas relativas) e atuando como proxy reverso para `/create`, `/guess/` e `/health`. Inclui `initContainer` (`wait-for-backend`) que aguarda o backend responder em `/health` antes de iniciar o NGINX, já que o NGINX resolve o `Service` do backend na inicialização. |
| `guess-game-web` | `Service` (`NodePort`) | — | Expõe o frontend diretamente na porta `30080` sem necessidade de Ingress Controller (compatível tanto com mapeamento de porta no `k3d` quanto com `kubectl port-forward`). |

### Decisões de Arquitetura

1. **Proxy reverso do NGINX integrado ao DNS do Kubernetes:** O `ConfigMap` configura `proxy_pass http://guess-game-backend:5000;` diretamente no `Service` `ClusterIP` do Kubernetes, garantindo que o IP virtual permaneça estável mesmo quando o HPA cria ou remove Pods do backend.
2. **Deployment sem `spec.replicas` fixo quando HPA está ativo:** O template `backend-deployment.yaml` omite `.spec.replicas` quando o HPA está habilitado. Isso evita conflito de propriedade de campo (*Server-Side Apply* do Helm 4 / `kubectl apply --server-side`) com o controlador de escala do Kubernetes durante um `helm upgrade`.
3. **Sem alterações no código da aplicação:** Os arquivos Python (`guess/`, `repository/`, `run.py`) e React (`frontend/src/`) foram preservados exatamente como no projeto original. As únicas configurações adicionadas pertencem à infraestrutura Kubernetes em `/k8s` e ao proxy NGINX.
4. **Helm Chart + Manifestos puros em `/k8s`:** Todo o provisionamento Kubernetes está dentro de `/k8s`, oferecendo um **Helm Chart** completo em `/k8s/helm/guess-game/` (para parametrizar versões, réplicas e recursos com facilidade) e os **manifestos YAML puros** equivalentes em `/k8s/manifests/`.

---

## Pré-requisitos

- Docker em execução
- `k3d`
- `kubectl`
- `helm` v3+ ou v4+ (dispensável caso utilize os manifestos YAML em `k8s/manifests/`)

---

## Como Instalar e Executar

### 1. Clonar o repositório

```bash
git clone https://github.com/adelazarini/trabalho-pratico-kubernetes-unidade-2.git
cd trabalho-pratico-kubernetes-unidade-2
```

### 2. Criar o cluster K3D

Crie o cluster mapeando a porta `8080` do host para a `NodePort` `30080` do frontend:

```bash
k3d cluster create guess-game -p "8080:30080@loadbalancer"
```

> **Caso você já esteja usando outro cluster K3D existente (sem `-p "8080:30080@loadbalancer"`):** não é necessário recriar o cluster; siga o passo 3 normalmente e utilize o `kubectl port-forward` indicado no passo 4.

### 3. Implantar a aplicação

Escolha **apenas uma** das duas formas abaixo:

#### Opção A (Recomendada): Usando Helm Chart

```bash
helm install guess-game ./k8s/helm/guess-game -n guess-game --create-namespace --wait
```

#### Opção B (Alternativa): Usando manifestos YAML puros

```bash
kubectl apply -f k8s/manifests/
kubectl wait --for=condition=Ready pod --all -n guess-game --timeout=180s
```

### 4. Verificar os recursos e acessar o sistema

Confirme se todos os Pods, Services, HPA e PVC estão saudáveis:

```bash
kubectl get pods,svc,hpa,pvc -n guess-game
```

Depois, acesse no navegador:

- **Via NodePort mapeada no `k3d`:** abra **http://localhost:8080**
- **Via `kubectl port-forward` (funciona em qualquer cluster K3D):**
  ```bash
  kubectl port-forward -n guess-game svc/guess-game-web 8080:80
  ```
  E abra **http://localhost:8080**.

---

## Como Jogar e Testar

1. Acesse **http://localhost:8080/maker**, digite uma palavra secreta (ex.: `kubernetes`) e clique em **Create Game**.
2. Copie o `Game ID` exibido na tela.
3. Acesse **http://localhost:8080/breaker**, informe o `Game ID` e envie suas tentativas para receber as dicas ou a confirmação (`Result: Correct`).

---

## Testes de Balanceamento, Autoescala, Resiliência e Persistência

### 1. Balanceamento de carga entre réplicas do backend

Envie múltiplas requisições para `/health` e acompanhe os logs de todos os Pods do backend simultaneamente:

```bash
for i in $(seq 1 10); do curl -s http://localhost:8080/health >/dev/null; done
kubectl logs -n guess-game -l app.kubernetes.io/component=backend --prefix --tail=10
```

Você verá as requisições distribuídas entre os múltiplos Pods `guess-game-backend-*`.

### 2. Autoescala do Backend com HPA

Em um terminal, observe o HPA e os Pods em tempo real:

```bash
kubectl get hpa,pods -n guess-game -w
```

Em outro terminal, gere carga HTTP contínua contra o endpoint `/health` (através do frontend NGINX):

```bash
for n in $(seq 1 8); do
  (while true; do curl -s http://localhost:8080/health >/dev/null; done) &
done
sleep 60
kill $(jobs -p)
```

Em ~15 a 45 segundos, o uso de CPU ultrapassará a meta de `50%` e o HPA escalará automaticamente `guess-game-backend` de **2** até **5 réplicas**. Após encerrar a carga e decorrida a janela de estabilização (`60s`), o HPA reduzirá novamente para **2 réplicas**.

### 3. Resiliência (Autorrecuperação de Pods)

Remova manualmente um Pod do backend e verifique que o Kubernetes sobe outro automaticamente:

```bash
kubectl get pods -n guess-game -l app.kubernetes.io/component=backend
kubectl delete pod <nome-de-um-pod-backend> -n guess-game
kubectl get pods -n guess-game -l app.kubernetes.io/component=backend
```

### 4. Persistência dos dados no Postgres

1. Crie um jogo em `/maker` e guarde o `game_id`.
2. Remova o Pod do Postgres:
   ```bash
   kubectl delete pod guess-game-postgres-0 -n guess-game
   kubectl wait --for=condition=Ready pod/guess-game-postgres-0 -n guess-game --timeout=120s
   ```
3. Como o código original da aplicação (`repository/postgres.py`) abre a conexão `psycopg2.connect(...)` uma única vez na inicialização do container, reinicie os Pods do backend para restabelecer o socket TCP com o novo Pod do Postgres:
   ```bash
   kubectl rollout restart deployment/guess-game-backend -n guess-game
   kubectl rollout status deployment/guess-game-backend -n guess-game
   ```
4. Acesse `/breaker` e consulte o mesmo `game_id`: o jogo salvo antes da queda continuará disponível no PVC `pgdata-guess-game-postgres-0`.

---

## Atualização de Versão dos Componentes (Sem Reconstruir Código)

As tags `1.0.0` e `1.1.0` das imagens da aplicação estão disponíveis no Docker Hub (`adelazarini/guess-backend` e `adelazarini/guess-web`), e o Postgres utiliza as tags oficiais (`16-alpine`, `16.4-alpine`, etc.).

### Atualizando com Helm

```bash
# Atualizar apenas o backend para a versão 1.1.0
helm upgrade guess-game ./k8s/helm/guess-game -n guess-game --set backend.image.tag=1.1.0 --wait

# Atualizar apenas o frontend/NGINX para a versão 1.1.0
helm upgrade guess-game ./k8s/helm/guess-game -n guess-game --set frontend.image.tag=1.1.0 --wait

# Atualizar o Postgres para 16.4-alpine mantendo os dados do PVC
helm upgrade guess-game ./k8s/helm/guess-game -n guess-game --set postgres.image.tag=16.4-alpine --wait
kubectl rollout restart deployment/guess-game-backend -n guess-game

# Rollback para a revisão anterior, se necessário
helm rollback guess-game 1 -n guess-game
```

> Também é possível editar as tags diretamente em [k8s/helm/guess-game/values.yaml](k8s/helm/guess-game/values.yaml) e rodar `helm upgrade guess-game ./k8s/helm/guess-game -n guess-game --wait`.

### Atualizando com manifestos puros

Altere o campo `image:` no respectivo arquivo em `k8s/manifests/` e reaplique com `kubectl apply -f k8s/manifests/`, ou use:

```bash
kubectl set image deployment/guess-game-backend backend=adelazarini/guess-backend:1.1.0 -n guess-game
kubectl set image deployment/guess-game-web web=adelazarini/guess-web:1.1.0 -n guess-game
```

---

## Limpeza do Ambiente

```bash
# Se instalou via Helm:
helm uninstall guess-game -n guess-game
kubectl delete pvc --all -n guess-game   # remove também os dados persistidos do banco
kubectl delete namespace guess-game

# Se instalou via manifestos puros:
kubectl delete -f k8s/manifests/

# Para remover o cluster k3d:
k3d cluster delete guess-game
```

---

## Estrutura do Repositório

```text
.
├── Dockerfile.backend                 # Dockerfile do backend Flask (Python 3.12)
├── frontend/
│   ├── Dockerfile                     # Multi-stage build React (Node 18) + NGINX (1.27-alpine)
│   └── ...                            # Código-fonte original do frontend React
├── guess/                             # Código-fonte original da API Flask
├── repository/                        # Camada de persistência original (Postgres/SQLite/DynamoDB)
├── nginx/
│   └── default.conf                   # Configuração NGINX de proxy reverso e SPA React
├── k8s/
│   ├── helm/
│   │   └── guess-game/
│   │       ├── Chart.yaml
│   │       ├── values.yaml
│   │       └── templates/
│   │           ├── _helpers.tpl
│   │           ├── backend-deployment.yaml
│   │           ├── backend-hpa.yaml
│   │           ├── backend-service.yaml
│   │           ├── frontend-configmap.yaml
│   │           ├── frontend-deployment.yaml
│   │           ├── frontend-service.yaml
│   │           ├── ingress.yaml
│   │           ├── postgres-secret.yaml
│   │           ├── postgres-service.yaml
│   │           ├── postgres-statefulset.yaml
│   │           └── NOTES.txt
│   └── manifests/
│       ├── 00-namespace.yaml
│       ├── 01-postgres-secret.yaml
│       ├── 02-postgres-service.yaml
│       ├── 03-postgres-statefulset.yaml
│       ├── 04-backend-service.yaml
│       ├── 05-backend-deployment.yaml
│       ├── 06-backend-hpa.yaml
│       ├── 07-frontend-configmap.yaml
│       ├── 08-frontend-service.yaml
│       └── 09-frontend-deployment.yaml
├── requirements.txt
├── run.py
└── README.md
```
