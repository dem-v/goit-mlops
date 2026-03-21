# goit-mlops

## Quick Start

### 1. Install dependencies
```bash
sudo ./install_dev_tools.sh
```

### 2. Save the model
```bash
python save_model.py
```

### 3. Build Docker images
```bash
docker build -f Dockerfile.fat -t ml-fat .
docker build -f Dockerfile.slim -t ml-slim .
```

### 4. Run inference
```bash
docker run --rm -v $(pwd):/data ml-fat  /data/your_image.jpg
docker run --rm -v $(pwd):/data ml-slim /data/your_image.jpg
```