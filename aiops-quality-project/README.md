# AIOps Quality Project — Iris Inference Service with Drift Detection

## Screenshots

### ArgoCD — All Applications Synced & Healthy
![ArgoCD](argo.png)

### Prometheus — Drift Detection Metric
![Prometheus](prom.png)

### Grafana — AIOps Inference Service Dashboard
![Grafana](graf.png)

### API — Predict Response with Drift Detected
![Predict with Drift](predict_drift.png)

---

## Architecture Overview

| Component | Role |
|---|---|
| **FastAPI** | REST inference service — `/predict` (Iris classification) and `/health` |
| **Alibi Detect (KSDrift)** | Statistical drift detection; triggers on batches of 10 requests |
| **Prometheus + Grafana** | Metrics scraping (`prometheus_fastapi_instrumentator`), custom counters and histograms, dashboard via ConfigMap |
| **Helm** | Kubernetes packaging — Deployment, Service, ServiceMonitor, Grafana dashboard ConfigMap |
| **ArgoCD** | GitOps continuous delivery — auto-syncs Helm chart from GitHub on every push |
| **GitLab CI** | Two-stage pipeline: `retrain` (manual) trains and saves model artifacts; `build` builds Docker image, pushes to GitLab registry, commits updated image tag back to repo |
| **Loki** | Structured log aggregation — pod logs (`kubectl logs`) are scraped by Loki and visible in Grafana |

---

## Project Structure

```
aiops-quality-project/
├── app/
│   ├── main.py                   # FastAPI service
│   └── requirements.txt
├── model/
│   └── train.py                  # Training script
├── helm/
│   ├── Chart.yaml
│   ├── values.yaml
│   └── templates/
│       ├── _helpers.tpl
│       ├── deployment.yaml
│       ├── service.yaml
│       ├── servicemonitor.yaml
│       └── grafana-dashboard.yaml
├── argocd/
│   └── application.yaml          # ArgoCD Application manifest
├── prometheus/
│   └── additionalScrapeConfigs.yaml
├── grafana/
│   └── dashboards.json           # Standalone dashboard JSON reference
├── Dockerfile
├── .gitlab-ci.yml
└── README.md
```

---

## Build Lambda Archives

This project is a Kubernetes inference service, not a Lambda-based system. Lambda archives are not applicable here. The equivalent deployment unit is a Docker image pushed to GitLab Container Registry and deployed via Helm/ArgoCD.

---

## How to Deploy

### 1. Spin up EKS cluster

```bash
cd eks-vpc-cluster
terraform apply
```

### 2. Spin up ArgoCD

```bash
cd eks-vpc-cluster/argocd
terraform apply
```

### 3. Configure GitLab CI

In your GitLab project go to **Settings → CI/CD → General pipelines** and set the CI config path to:

```
aiops-quality-project/.gitlab-ci.yml
```

### 4. Push to trigger the pipeline

```bash
git push origin final-project
```

The pipeline will:
1. (Optional manual step) Retrain the model
2. Build and push the Docker image to `$CI_REGISTRY_IMAGE/aiops-inference`
3. Update `helm/values.yaml` with the new image tag
4. ArgoCD detects the change and auto-syncs the Helm chart

---

## How to Test the API

### Port-forward the service

```bash
kubectl port-forward svc/aiops-inference -n application 8000:8000
```

### Normal prediction (Iris-like features)

```bash
curl -X POST http://localhost:8000/predict \
  -H "Content-Type: application/json" \
  -d '{"features": [5.1, 3.5, 1.4, 0.2]}'
```

Expected response:

```json
{
  "prediction": 0,
  "probabilities": [0.97, 0.02, 0.01],
  "drift_detected": false
}
```

### Drift-triggering requests (anomalous values)

Send 10 requests with extreme out-of-distribution values:

```bash
for i in $(seq 1 10); do
  curl -s -X POST http://localhost:8000/predict \
    -H "Content-Type: application/json" \
    -d '{"features": [100.0, 0.001, 50.0, 0.001]}' | python3 -m json.tool
done
```

The 10th request will trigger drift detection. The response will include `"drift_detected": true` and a WARNING will appear in the pod logs.

---

## How to Verify Logging

```bash
kubectl logs -n application -l app.kubernetes.io/name=aiops-inference --tail=100 -f
```

Look for lines like:

```
WARNING  DRIFT DETECTED in batch of 10 samples! result=...
INFO     Prediction: class=0, proba=[...], drift_detected=True
```

---

## How to Verify Drift Detection

1. Port-forward the service (see above)
2. Send 10+ anomalous requests (see above)
3. Check logs for the `WARNING` line confirming drift
4. The Prometheus counter `aiops_drift_detected_total{reason="ks_drift"}` will increment

---

## How to Check Grafana

### Port-forward Grafana

```bash
kubectl port-forward svc/prometheus-operator-grafana -n infra-tools 3000:80
```

### Login

- URL: http://localhost:3000
- Username: `admin`
- Password: `prom-operator`

### Find the dashboard

Navigate to **Dashboards → Browse** and find **"AIOps Inference Service"**.

The dashboard shows:
- HTTP request rate
- p95 request latency
- Drift detections total (stat panel with color thresholds)

---

## How to Trigger Model Retrain

1. Go to your GitLab project → **CI/CD → Pipelines**
2. Click **Run pipeline**
3. Select branch `final-project`
4. Click **Run pipeline** — then manually trigger the `retrain-model` job

The job will:
- Run `model/train.py` inside a `python:3.10-slim` container
- Save `model/model.pkl` and `model/reference_data.npy` as CI artifacts (available for 1 hour)

---

## How Model Updates Flow to Production

1. `retrain-model` job runs and produces model artifacts
2. `build-and-push` job picks up artifacts (via `needs: retrain-model`)
3. Docker image is built (model files baked in via `RUN python model/train.py`)
4. Image pushed with `$CI_COMMIT_SHORT_SHA` tag and `latest`
5. CI commits updated `helm/values.yaml` with new image tag back to the branch `[skip ci]`
6. ArgoCD detects the git change and auto-syncs the Helm release
7. Kubernetes rolls out the new Deployment with zero downtime

---

## Required GitLab CI Variables

| Variable | Description |
|---|---|
| `CI_REGISTRY_USER` | Auto-provided by GitLab for registry auth |
| `CI_REGISTRY_PASSWORD` | Auto-provided by GitLab for registry auth |
| `CI_REGISTRY` | Auto-provided by GitLab (registry hostname) |
| `CI_JOB_TOKEN` | Auto-provided by GitLab for git push auth |
| `AWS_ACCESS_KEY_ID` | Required if the pipeline integrates with AWS Step Functions or S3 |
| `AWS_SECRET_ACCESS_KEY` | Required if the pipeline integrates with AWS Step Functions or S3 |

---

## Example JSON Input / Output

**Request:**

```json
POST /predict
{
  "features": [6.3, 2.9, 5.6, 1.8]
}
```

**Response (no drift):**

```json
{
  "prediction": 2,
  "probabilities": [0.001, 0.08, 0.919],
  "drift_detected": false
}
```

**Response (drift detected, after 10th anomalous request in window):**

```json
{
  "prediction": 1,
  "probabilities": [0.12, 0.65, 0.23],
  "drift_detected": true
}
```
