# Lesson 8-9: MLflow Experiments with ArgoCD

## Infrastructure

MLflow, MinIO, PostgreSQL, and Prometheus PushGateway are deployed to an EKS cluster via ArgoCD.
ArgoCD manifests are in `argocd/applications/`.

### Verify services are running

```bash
kubectl get applications -n infra-tools
kubectl get pods -n application
kubectl get pods -n monitoring
```

### Port-forward all services

Open four terminals:

```bash
# MLflow Tracking UI (http://localhost:5000)
kubectl port-forward svc/mlflow -n application 5000:5000

# MinIO S3 artifact store (http://localhost:9000)
kubectl port-forward svc/minio -n application 9000:9000

# Prometheus PushGateway (http://localhost:9091)
kubectl port-forward svc/prometheus-pushgateway -n monitoring 9091:9091

# Grafana (http://localhost:3000)
kubectl port-forward svc/prometheus-operator-grafana -n infra-tools 3000:80
```

## Running the training script

### Prerequisites

```bash
pip install -r requirements.txt
```

Copy `.env.example` to `.env` and adjust values if needed (defaults work with the port-forwards above).

### Run

```bash
python train_and_push.py
```

The script will:
- Train a Logistic Regression model on the Iris dataset with 3 different hyperparameter sets
- Log parameters, metrics, and model artifacts to MLflow
- Push `mlflow_accuracy` and `mlflow_loss` metrics to Prometheus PushGateway (labelled by `run_id`)
- Find the best run by accuracy and save the model to `best_model/`

## Viewing metrics in Grafana

1. Open http://localhost:3000
2. Login: `admin` / `prom-operator`
3. Go to **Explore → Prometheus**
4. Query `mlflow_accuracy` or `mlflow_loss`

## Screenshots

### MLflow UI — experiment runs
![MLflow UI](mlflow.png)

### Grafana — mlflow_accuracy and mlflow_loss metrics
![Grafana](grafana.png)
