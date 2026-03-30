# Lesson 9-10: MLOps Train Automation with AWS Step Functions

## Architecture

A GitLab CI pipeline triggers an AWS Step Function on every push. The Step Function sequentially invokes two Lambda functions:

1. **validateData** — validates input data before training
2. **logMetrics** — logs metrics after training completes

## Project Structure

```
mlops-train-automation/
├── terraform/
│   ├── main.tf          # IAM roles, Lambda functions, Step Function
│   ├── variables.tf     # Region and AWS profile variables
│   └── lambda/
│       ├── validate.py
│       ├── log_metrics.py
│       ├── validate.zip
│       └── log_metrics.zip
├── .gitlab-ci.yml
└── README.md
```

## Build Lambda Archives

```bash
cd terraform/lambda
zip validate.zip validate.py
zip log_metrics.zip log_metrics.py
```

## Deploy Infrastructure

```bash
cd terraform
terraform init
terraform apply
```

After apply, note the output:
```
state_machine_arn = "arn:aws:states:us-east-1:<account-id>:stateMachine:MLOpsPipeline"
```

## Manually Start the Step Function

```bash
aws stepfunctions start-execution \
  --state-machine-arn "arn:aws:states:us-east-1:<account-id>:stateMachine:MLOpsPipeline" \
  --name "manual-run-$(date +%s)" \
  --input '{"source":"manual","commit":"local"}' \
  --profile goit-terraform \
  --region us-east-1
```

## GitLab CI Setup

### Required CI Variables (Settings → CI/CD → Variables)

| Variable | Description |
|---|---|
| `AWS_ACCESS_KEY_ID` | AWS access key |
| `AWS_SECRET_ACCESS_KEY` | AWS secret key |
| `STATE_MACHINE_ARN` | ARN from `terraform output state_machine_arn` |

### How It Works

On every push, the `train-model` job runs `aws stepfunctions start-execution` passing:

```json
{
  "source": "gitlab-ci",
  "commit": "<short commit SHA>"
}
```

The Step Function then runs `validateData → logMetrics` in sequence.

## Terraform Destroy

```bash
cd terraform
terraform destroy
```
