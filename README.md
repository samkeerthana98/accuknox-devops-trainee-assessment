# Wisecow — Cow Wisdom Web Server

Wisecow is a tiny bash web server that serves a randomly generated `cowsay` quote on every HTTP request. This repository packages it as a Docker image, deploys it to Kubernetes (Minikube), exposes it over HTTPS via an nginx Ingress, and builds the image automatically with GitHub Actions.

## Contents

```
wisecow.sh                      # The application (bash + netcat HTTP server)
Dockerfile                      # Debian slim image with fortune, cowsay, netcat
.dockerignore
k8s/namespace.yaml              # wisecow namespace
k8s/deployment.yaml             # 1 replica, container port 4499
k8s/service.yaml                # ClusterIP, service port 80 -> 4499
k8s/ingress.yaml                # nginx Ingress, TLS for wisecow.local
.github/workflows/ci-cd.yaml    # CI: build & push image to GHCR
scripts/system_health.sh        # CPU / memory / disk monitor
scripts/application_health.sh  # URL health checker
```

## 1. Overview and architecture

```
Browser / curl
     |
     v  https://wisecow.local (TLS, self-signed cert in Secret wisecow-tls)
[nginx Ingress controller]  -- k8s ingress addon
     |
     v  Service wisecow (ClusterIP, port 80)
[Pod wisecow]  wisecow:latest, container port 4499
     |
     v  bash: netcat listener + fortune | cowsay
```

- The app itself is `wisecow.sh`: a bash script that serves one HTML snippet (`<pre>cowsay ...</pre>`) per request over plain HTTP on port 4499.
- The container adds `fortune-mod`, `fortunes-min`, `cowsay` and `netcat-openbsd` on `debian:bookworm-slim`. On Debian, `cowsay`/`fortune` install into `/usr/games`, so the Dockerfile links them into `/usr/local/bin`.
- TLS is terminated at the Ingress; the pod itself still speaks HTTP.

## 2. Prerequisites

- Git
- Docker (Docker Desktop on Windows)
- kubectl
- Minikube (with the `ingress` addon)
- openssl (to generate the self-signed certificate)
- bash and curl (to run the health scripts)

## 3. Build and run the Docker image

```bash
docker build -t wisecow:latest .
docker run -d --name wisecow -p 4499:4499 wisecow:latest
curl http://localhost:4499/
```

Expected response (random quote):

```
<pre> _______________________________________
/ Noise proves nothing. Often a hen who \
| has merely laid an egg cackles as if  |
\ she laid an asteroid. -- Mark Twain   /
 ---------------------------------------
        \   ^__^
         \  (oo)\_______
            (__)\       )\/\
                ||----w |
                ||     ||</pre>
```

Stop and remove with `docker rm -f wisecow`.

## 4. Deploy to Kubernetes (Minikube)

```bash
minikube start --driver=docker          # start the local cluster
minikube addons enable ingress          # needed for HTTPS later
minikube image load wisecow:latest      # make the local image available

kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml
```

Verify:

```bash
kubectl get pods -n wisecow
# NAME                      READY   STATUS    RESTARTS   AGE
# wisecow-6ff695565-fxt64   1/1     Running   0          114m

kubectl get svc -n wisecow
# NAME      TYPE        CLUSTER-IP       PORT(S)   AGE
# wisecow   ClusterIP   10.106.140.245   80/TCP    121m
```

## 5. Access via port-forward

```bash
kubectl port-forward -n wisecow svc/wisecow 4499:80
```

Then open or curl `http://localhost:4499/`. Expected: an HTTP 200 response with a cowsay fortune (see section 3).

## 6. HTTPS / TLS with a self-signed certificate

Generate a certificate for `wisecow.local` (keep the files out of Git — `tls/`, `*.key` and `*.crt` are in `.gitignore`):

```bash
mkdir -p tls
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout tls/wisecow.local.key -out tls/wisecow.local.crt \
  -subj "/CN=wisecow.local" -addext "subjectAltName=DNS:wisecow.local"
```

Create the TLS Secret in the `wisecow` namespace:

```bash
kubectl create secret tls wisecow-tls \
  --cert=tls/wisecow.local.crt --key=tls/wisecow.local.key -n wisecow
```

Apply the Ingress:

```bash
kubectl apply -f k8s/ingress.yaml
kubectl get ingress -n wisecow
# NAME     CLASS   HOSTS           ADDRESS      PORTS      AGE
# wisecow  nginx   wisecow.local   192.168.49.2  80, 443    11s
```

Test inside the cluster (SSH into the Minikube node and use the ingress NodePort; the port is shown by `kubectl get svc -n ingress-nginx ingress-nginx-controller`):

```bash
minikube ssh
curl -sk --resolve wisecow.local:32063:127.0.0.1 https://wisecow.local:32063/
```

Expected: the cowsay response over HTTPS (TLS 1.3, cert issued for `wisecow.local`; `-k` is needed because the certificate is self-signed).

From the host machine, `https://wisecow.local` is reachable when `wisecow.local` resolves to the Minikube node and the NodePort is used (e.g. add an entry to your hosts file pointing `wisecow.local` at the Minikube IP and use the 443 NodePort, or use `kubectl port-forward -n ingress-nginx svc/ingress-nginx-controller 8443:443` and `curl -sk --resolve wisecow.local:8443:127.0.0.1 https://wisecow.local:8443/`).

## 7. GitHub Actions CI (image published to GHCR)

`.github/workflows/ci-cd.yaml`:

- Triggers on every push to `main` and every PR targeting `main`.
- PRs: the Docker image is built only (no registry access).
- Pushes to `main`: the workflow logs in to GitHub Container Registry with the built-in `GITHUB_TOKEN` and pushes:
  - `ghcr.io/samkeerthana98/accuknox-devops-trainee-assessment:latest`
  - `ghcr.io/samkeerthana98/accuknox-devops-trainee-assessment:sha-<commit-sha>`
- Workflow permissions: `contents: read`, `packages: write`. No personal access token is needed.

Kubernetes deployment is automated for pushes to `main`:

1. The `build` job builds the Docker image and publishes it to GHCR with both `latest` and a commit-specific tag (`sha-<short-commit-sha>`).
2. After a successful build, the `deploy` job runs on the Windows self-hosted GitHub Actions runner labelled `self-hosted, Windows, minikube`.
3. The deploy job applies the Kubernetes manifests, updates the `wisecow` Deployment to the exact commit-SHA image, and waits for the rollout to complete (`kubectl rollout status`, 120 s timeout).

Pull requests only build the image; they never deploy.

## 8. Health scripts

System resources (`scripts/system_health.sh`):

```bash
./scripts/system_health.sh
# override thresholds (percent):
CPU_THRESHOLD=90 MEM_THRESHOLD=85 DISK_THRESHOLD=70 ./scripts/system_health.sh
```

Application URL check (`scripts/application_health.sh`):

```bash
./scripts/application_health.sh http://localhost:4499/
TIMEOUT=5 ./scripts/application_health.sh https://wisecow.local/
```

## 9. Expected outputs

`system_health.sh` (all resources under threshold):

```
=== System Health Report: d4fa4f64b32a (Wed Dec  9 09:47:45 UTC 2026) ===
Thresholds: CPU 80% | MEM 80% | DISK 80%

CPU          OK: 3% (threshold 80%)
Memory       OK: 60.2% (threshold 80%)
Disk         OK: 8% (threshold 80%)

Top 5 processes by CPU usage:
    PID COMMAND         %CPU
    191 bash             0.9
      1 bash             0.6
    201 ps               0.0
    202 head             0.0

Overall status: OK - all resources within thresholds.
```

With lowered thresholds every check prints `WARNING: <value>% (threshold <n>%)` and the exit code is 2; exit 0 means everything is OK. Missing required commands produce an explicit error and exit code 1.

`application_health.sh`:

| Scenario | HTTP status | Status | Exit code |
|---|---|---|---|
| App responding 200 | 200 | UP | 0 |
| Nothing listening | N/A | DOWN | 1 |
| HTTP 404 | 404 | DOWN | 1 |
| No URL given | usage message | — | 2 |

## 10. Troubleshooting

- **`/usr/bin/env: 'bash\r': No such file or directory` in the container** — the script has Windows CRLF line endings. The Dockerfile normalizes them with `sed -i 's/\r$//'`; if you copy the script elsewhere, convert with `dos2unix` or your editor's LF setting.
- **`fortune` or `cowsay` "not found" in the container** — on Debian these install into `/usr/games`. The Dockerfile symlinks them into `/usr/local/bin`; the `fortunes-min` package supplies the quote database.
- **Minikube start fails with `icacls.exe` not recognized (Windows)** — `C:\Windows\System32` is missing from the PATH of the shell running Minikube. Add it, run `minikube delete`, then `minikube start --driver=docker` again.
- **Pod stuck in `ImagePullBackOff`** — the cluster cannot pull the GHCR image. The Deployment references `ghcr.io/samkeerthana98/accuknox-devops-trainee-assessment` with `imagePullPolicy: Always`. Check: (1) the GHCR package visibility — it is public, so no pull secret is needed, but a private package would require one; (2) that the image tag the deploy job set (e.g. `sha-<short-commit>`) was actually pushed to GHCR; (3) the exact reason with `kubectl describe pod -n wisecow <pod-name>` (Events section) or `kubectl get events -n wisecow`.
- **Ingress has no ADDRESS** — wait for the `ingress-nginx-controller` pod in the `ingress-nginx` namespace to become ready, or check `minikube addons list` shows ingress enabled.
- **`curl https://<minikube-ip>` times out from the host** — with the Docker driver the cluster runs inside the Docker Desktop VM; use a NodePort, `minikube tunnel`, or an `ingress-nginx` port-forward as described in section 6. Testing with `minikube ssh` + `curl -k` from inside the node always works.
- **`curl: (60) SSL certificate problem`** — expected with a self-signed certificate; use `curl -k` or import `tls/wisecow.local.crt` into your trust store.
- **`curl: (6) Could not resolve host: wisecow.local`** — the host name is not a real DNS name. Add `wisecow.local` to your hosts file, or use curl's `--resolve` flag as shown above.
- **Others cannot pull the GHCR image** — the package is currently public. If it is ever switched to private, the cluster would need an imagePullSecret (a PAT with `read:packages`) or the visibility changed back in the package settings on GitHub.
