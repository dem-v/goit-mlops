import os
import numpy as np
import joblib
from pathlib import Path
from sklearn.datasets import load_iris
from sklearn.linear_model import LogisticRegression
from sklearn.model_selection import train_test_split
from sklearn.metrics import accuracy_score

# Resolve model directory relative to this file, regardless of cwd
MODEL_DIR = Path(__file__).parent

os.makedirs(MODEL_DIR, exist_ok=True)

# Load dataset
iris = load_iris()
X, y = iris.data, iris.target

# Split
X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.2, random_state=42)

# Train
clf = LogisticRegression(max_iter=200, random_state=42)
clf.fit(X_train, y_train)

# Evaluate
y_pred = clf.predict(X_test)
acc = accuracy_score(y_test, y_pred)
print(f"Accuracy: {acc:.4f}")

# Save model
model_path = MODEL_DIR / "model.pkl"
joblib.dump(clf, model_path)
print(f"Model saved to: {model_path}")

# Save reference data (training features for drift detection)
ref_path = MODEL_DIR / "reference_data.npy"
np.save(ref_path, X_train)
print(f"Reference data saved to: {ref_path}")
