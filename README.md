# OpenShift Logging + LokiStack Configuration

Interactive installer for LokiStack, ClusterLogForwarder, and Logging UIPlugin on OpenShift.

## One-command install

```bash
$ curl -fsSL https://raw.githubusercontent.com/kiranrpatil12/Loggingconfiguration/main/install-logging-lokistack.sh -o install-logging-lokistack.sh

$ chmod +x install-logging-lokistack.sh 

$ ./install-logging-lokistack.sh
```

## Prerequisites

Complete these steps **before** running the script.

### 1. OpenShift cluster

- `oc` CLI installed
- Logged in with **cluster-admin** access (`oc login`)
- Operators installed:
  - Loki Operator
  - Cluster Logging Operator
  - Cluster Observability Operator (for UIPlugin / Observe → Logs)

### 2. S3 bucket (create first)

Create an S3 bucket for Loki storage **before** running the installer. The script does **not** create the bucket.

Example (AWS CLI):

```bash
aws s3api create-bucket --bucket YOUR-UNIQUE-BUCKET-NAME --region us-east-1
```

For regions other than `us-east-1`, add `--create-bucket-configuration LocationConstraint=YOUR-REGION`.

### 3. Gather AWS / S3 details (have these ready)

You will be prompted for the following. Collect them **before** you run the script:

| Item | Description | Example |
|------|-------------|---------|
| **Bucket name** | Your existing S3 bucket | `my-company-loki-logs` |
| **Region** | AWS region where the bucket lives | `us-east-1` |
| **Access key ID** | IAM user access key with read/write to the bucket | `AKIA...` |
| **Secret access key** | Matching secret for the access key | `wJalr...` |

The script also asks for an **S3 endpoint** (default: `https://s3.<region>.amazonaws.com`).

**IAM permissions:** the access key needs at least `s3:ListBucket`, `s3:GetObject`, `s3:PutObject`, and `s3:DeleteObject` on the bucket (Loki read/write).

### 4. Workstation

- `bash` 3.2 or newer
- Supported OS: macOS, Ubuntu, Debian, Fedora, RHEL

## Download and run locally

```bash
curl -fsSL https://raw.githubusercontent.com/kiranrpatil12/Loggingconfiguration/main/install-logging-lokistack.sh -o install-logging-lokistack.sh
chmod +x install-logging-lokistack.sh
./install-logging-lokistack.sh
```

## Supported platforms

macOS, Ubuntu, Debian, Fedora, RHEL (bash 3.2+)
