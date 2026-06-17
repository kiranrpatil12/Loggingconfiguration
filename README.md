# OpenShift Logging + LokiStack Configuration

Interactive installer for LokiStack, ClusterLogForwarder, and Logging UIPlugin on OpenShift.

## One-command install

```bash
curl -fsSL https://raw.githubusercontent.com/kiranrpatil12/Loggingconfiguration/main/install-logging-lokistack.sh | bash
```

## Prerequisites

- `oc` installed and logged in with cluster-admin
- Operators installed: Loki Operator, Cluster Logging Operator, Cluster Observability Operator
- S3 bucket already created
- AWS access key and secret key for the bucket

## Download and run locally

```bash
curl -fsSL https://raw.githubusercontent.com/kiranrpatil12/Loggingconfiguration/main/install-logging-lokistack.sh -o install-logging-lokistack.sh
chmod +x install-logging-lokistack.sh
./install-logging-lokistack.sh
```

## Supported platforms

macOS, Ubuntu, Debian, Fedora, RHEL (bash 3.2+)
