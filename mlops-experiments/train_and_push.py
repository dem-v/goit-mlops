import os
import shutil
from dotenv import load_dotenv
load_dotenv()

import mlflow
from sklearn.datasets import load_iris
from sklearn.linear_model import LogisticRegression
from sklearn.model_selection import train_test_split
from sklearn.metrics import accuracy_score, log_loss
from prometheus_client import CollectorRegistry, Gauge, push_to_gateway

EXPERIMENT_NAME = "Iris Classification"
PUSHGATEWAY_URL = os.environ["PUSHGATEWAY_URL"]

mlflow.set_tracking_uri(os.environ["MLFLOW_TRACKING_URI"])

experiment = mlflow.get_experiment_by_name(EXPERIMENT_NAME)
if experiment is None:
    experiment_id = mlflow.create_experiment(EXPERIMENT_NAME)
else:
    experiment_id = experiment.experiment_id

X, y = load_iris(return_X_y=True)
X_train, X_test, y_train, y_test = train_test_split(X, y, random_state=42)

param_grid = [
    {"learning_rate": 0.01, "epochs": 100},
    {"learning_rate": 0.05, "epochs": 200},
    {"learning_rate": 0.1,  "epochs": 300},
]

results = []

for params in param_grid:
    learning_rate = params["learning_rate"]
    epochs = params["epochs"]

    with mlflow.start_run(experiment_id=experiment_id) as run:
        run_id = run.info.run_id

        mlflow.log_param("learning_rate", learning_rate)
        mlflow.log_param("epochs", epochs)

        model = LogisticRegression(C=learning_rate, max_iter=epochs)
        model.fit(X_train, y_train)

        y_pred = model.predict(X_test)
        y_proba = model.predict_proba(X_test)

        acc = accuracy_score(y_test, y_pred)
        loss = log_loss(y_test, y_proba)

        mlflow.log_metric("accuracy", acc)
        mlflow.log_metric("loss", loss)
        model_info = mlflow.sklearn.log_model(model, "model")

        registry = CollectorRegistry()
        g_acc = Gauge("mlflow_accuracy", "MLflow run accuracy",
                      ["run_id"], registry=registry)
        g_loss = Gauge("mlflow_loss", "MLflow run loss",
                       ["run_id"], registry=registry)
        g_acc.labels(run_id=run_id).set(acc)
        g_loss.labels(run_id=run_id).set(loss)
        push_to_gateway(PUSHGATEWAY_URL, job="mlflow_training",
                        registry=registry)

        print(f"run_id={run_id}  lr={learning_rate}  epochs={epochs}  "
              f"accuracy={acc:.4f}  loss={loss:.4f}")

        results.append({"run_id": run_id, "accuracy": acc, "loss": loss, "model_uri": model_info.model_uri})

best = max(results, key=lambda r: r["accuracy"])
print(f"\nBest run: {best['run_id']} (accuracy={best['accuracy']:.4f})")

best_model_path = "best_model"
if os.path.exists(best_model_path):
    shutil.rmtree(best_model_path)

local_path = mlflow.artifacts.download_artifacts(artifact_uri=best["model_uri"])
shutil.copytree(local_path, best_model_path)
print(f"Best model saved to {best_model_path}/")
