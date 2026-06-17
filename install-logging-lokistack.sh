#!/usr/bin/env bash
#
# Configure LokiStack + ClusterLogForwarder on OpenShift (operators already installed).
#
# Portable: macOS, Ubuntu, Debian, Fedora, RHEL (bash 3.2+).
#
# Prerequisites:
#   - Loki Operator, Cluster Logging Operator, Cluster Observability Operator installed
#   - oc logged in with cluster-admin
#
# Usage:
#   ./install-logging-lokistack.sh
#   curl -fsSL https://raw.githubusercontent.com/kiranrpatil12/Loggingconfiguration/main/install-logging-lokistack.sh | bash
#
if [ -z "${BASH_VERSION:-}" ]; then
  echo "ERROR: run with bash (not sh): bash $0" >&2
  exit 1
fi

set -euo pipefail

LOGGING_NS="${LOGGING_NS:-openshift-logging}"
LOKI_NS="${LOKI_NS:-openshift-logging}"

LOKI_STACK_NAME="${LOKI_STACK_NAME:-}"
LOKI_SECRET_NAME="${LOKI_SECRET_NAME:-}"
LOKI_SIZE="${LOKI_SIZE:-}"
LOKI_STORAGE_CLASS="${LOKI_STORAGE_CLASS:-gp3-csi}"
LOKI_SCHEMA_DATE="${LOKI_SCHEMA_DATE:-2024-10-23}"

CLF_NAME="${CLF_NAME:-}"
SA_NAME="${SA_NAME:-collector}"
UI_PLUGIN_NAME="${UI_PLUGIN_NAME:-logging}"

S3_BUCKET="${S3_BUCKET:-}"
S3_REGION="${S3_REGION:-}"
S3_ENDPOINT="${S3_ENDPOINT:-}"
AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-}"
AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-}"

COLLECT_APPLICATION="${COLLECT_APPLICATION:-}"
COLLECT_INFRASTRUCTURE="${COLLECT_INFRASTRUCTURE:-}"
COLLECT_AUDIT="${COLLECT_AUDIT:-}"
CONFIGURE_UI_PLUGIN="${CONFIGURE_UI_PLUGIN:-}"

WAIT_TIMEOUT="${WAIT_TIMEOUT:-600s}"
LOKI_WAIT_TIMEOUT="${LOKI_WAIT_TIMEOUT:-120s}"
WAIT_LOKI_PODS="${WAIT_LOKI_PODS:-false}"
NON_INTERACTIVE="${NON_INTERACTIVE:-false}"

log() {
  echo "[$(date '+%H:%M:%S')] $*"
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "$1 is required but not installed"
}

is_yes() {
  case "$1" in
    y|Y|yes|Yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

is_no() {
  case "$1" in
    n|N|no|No|NO) return 0 ;;
    *) return 1 ;;
  esac
}

prompt() {
  local var_name="$1" message="$2" default="${3:-}" value=""
  if [ -n "$(eval "printf '%s' \"\${${var_name}:-}\"")" ]; then
    return 0
  fi
  if [ -n "$default" ]; then
    read -r -p "${message} [${default}]: " value
    value="${value:-$default}"
  else
    while [ -z "$value" ]; do
      read -r -p "${message}: " value
      [ -n "$value" ] || echo "  Value is required."
    done
  fi
  eval "${var_name}=\"\${value}\""
}

prompt_yes_no() {
  local var_name="$1" message="$2" default="${3:-y}" hint answer
  if [ -n "$(eval "printf '%s' \"\${${var_name}:-}\"")" ]; then
    return 0
  fi
  hint="Y/n"
  [ "$default" = "n" ] && hint="y/N"
  read -r -p "${message} [${hint}]: " answer
  answer="${answer:-$default}"
  if is_yes "$answer"; then
    eval "${var_name}=true"
  elif is_no "$answer"; then
    eval "${var_name}=false"
  else
    if [ "$default" = "y" ]; then
      eval "${var_name}=true"
    else
      eval "${var_name}=false"
    fi
  fi
}

show_prerequisites() {
  echo
  echo "=============================================="
  echo "  Prerequisites (complete BEFORE continuing)"
  echo "=============================================="
  echo
  echo "OpenShift cluster:"
  echo "  [ ] oc CLI installed and logged in (oc login) with cluster-admin"
  echo "  [ ] Loki Operator installed"
  echo "  [ ] Cluster Logging Operator installed"
  echo "  [ ] Cluster Observability Operator installed (for Observe -> Logs UI)"
  echo
  echo "S3 object storage (prepare first - this script does NOT create the bucket):"
  echo "  [ ] S3 bucket already created in AWS (or compatible S3)"
  echo "  [ ] S3 bucket name"
  echo "  [ ] AWS region (e.g. us-east-1)"
  echo "  [ ] AWS access key ID (IAM user with read/write access to the bucket)"
  echo "  [ ] AWS secret access key"
  echo
  echo "IAM access needs at least: s3:ListBucket, s3:GetObject, s3:PutObject, s3:DeleteObject"
  echo
  echo "Example - create bucket with AWS CLI:"
  echo "  aws s3api create-bucket --bucket YOUR-UNIQUE-BUCKET --region us-east-1"
  echo
  echo "=============================================="
}

confirm_prerequisite() {
  local message="$1"
  local answer=""
  while true; do
    read -r -p "${message} [y/N]: " answer
    if is_yes "$answer"; then
      return 0
    elif is_no "$answer"; then
      echo
      echo "Setup incomplete. Gather the items above, then run this script again."
      exit 0
    else
      echo "  Please answer y (yes) or n (no)."
    fi
  done
}

acknowledge_prerequisites() {
  show_prerequisites

  echo "Confirm each item before configuration starts."
  echo

  require_cmd oc
  if ! oc whoami >/dev/null 2>&1; then
    echo "WARNING: oc is not logged in. Run: oc login <cluster-url>"
  else
    echo "OpenShift user: $(oc whoami)"
  fi
  echo

  confirm_prerequisite "1/8  Are you logged in to OpenShift with cluster-admin (oc login)?"
  confirm_prerequisite "2/8  Is the Loki Operator installed on the cluster?"
  confirm_prerequisite "3/8  Is the Cluster Logging Operator installed?"
  confirm_prerequisite "4/8  Is the Cluster Observability Operator installed?"
  confirm_prerequisite "5/8  Have you already CREATED the S3 bucket for Loki storage?"
  confirm_prerequisite "6/8  Do you have the S3 bucket name ready?"
  confirm_prerequisite "7/8  Do you have the AWS region and access key ID ready?"
  confirm_prerequisite "8/8  Do you have the AWS secret access key ready?"

  echo
  echo "All prerequisites acknowledged. Starting configuration..."
  echo
}

collect_user_input() {
  acknowledge_prerequisites

  echo "=============================================="
  echo "  Logging Configuration (operators pre-installed)"
  echo "=============================================="
  echo
  echo "Step 1 - S3 secret credentials (created first after confirm)"
  echo "Press Enter to accept defaults in [brackets]."
  echo

  prompt LOKI_NS             "Namespace for Loki secret and LokiStack" "openshift-logging"
  prompt LOKI_SECRET_NAME    "Loki S3 secret name"                     "logging-loki-s3"
  prompt S3_BUCKET           "S3 bucket name"                          ""

  echo
  echo "--- AWS credentials ---"
  prompt AWS_ACCESS_KEY_ID       "AWS access key ID"                   ""
  prompt AWS_SECRET_ACCESS_KEY   "AWS secret access key"               ""
  prompt S3_REGION               "AWS region"                          ""

  S3_ENDPOINT="${S3_ENDPOINT:-https://s3.${S3_REGION}.amazonaws.com}"
  prompt S3_ENDPOINT         "S3 endpoint"                             "${S3_ENDPOINT}"

  echo
  echo "--- LokiStack ---"
  prompt LOKI_STACK_NAME     "LokiStack name"                          "logging-loki"
  prompt LOKI_SIZE           "LokiStack size (1x.pico|1x.demo|1x.extra-small|1x.small|1x.medium)" ""
  prompt LOKI_STORAGE_CLASS  "Storage class"                           "gp3-csi"

  echo
  echo "--- ClusterLogForwarder ---"
  prompt CLF_NAME            "ClusterLogForwarder name"                "instance"
  prompt SA_NAME             "Service account name"                   "collector"
  prompt LOGGING_NS          "Logging / CLF namespace"                  "openshift-logging"

  echo
  echo "--- Log types to collect ---"
  prompt_yes_no COLLECT_APPLICATION     "Collect application logs?"     y
  prompt_yes_no COLLECT_INFRASTRUCTURE  "Collect infrastructure logs?"  y
  prompt_yes_no COLLECT_AUDIT           "Collect audit logs?"           n

  echo
  echo "--- Observability UI ---"
  prompt_yes_no CONFIGURE_UI_PLUGIN     "Create UIPlugin for Observe -> Logs?" y

  echo
  echo "=============================================="
  echo "  Summary"
  echo "=============================================="
  echo "  [1] Secret ${LOKI_SECRET_NAME} in ${LOKI_NS}"
  echo "      bucket=${S3_BUCKET} region=${S3_REGION} endpoint=${S3_ENDPOINT}"
  echo "      access_key=${AWS_ACCESS_KEY_ID} secret_key=${AWS_SECRET_ACCESS_KEY}"
  echo "  [2] LokiStack ${LOKI_STACK_NAME} size=${LOKI_SIZE} storageClass=${LOKI_STORAGE_CLASS}"
  echo "  [3] CLF ${CLF_NAME} -> LokiStack"
  echo "      logs: app=${COLLECT_APPLICATION} infra=${COLLECT_INFRASTRUCTURE} audit=${COLLECT_AUDIT}"
  echo "  [4] UIPlugin: ${CONFIGURE_UI_PLUGIN}"
  echo "=============================================="
  echo

  local confirm=""
  read -r -p "Create secret and apply configuration? [y/N]: " confirm
  if is_yes "$confirm"; then
    :
  else
    echo "Aborted."
    exit 0
  fi
}

validate_inputs() {
  LOKI_STACK_NAME="${LOKI_STACK_NAME:-logging-loki}"
  LOKI_SIZE="${LOKI_SIZE:-1x.extra-small}"
  CLF_NAME="${CLF_NAME:-instance}"
  LOKI_SECRET_NAME="${LOKI_SECRET_NAME:-logging-loki-s3}"
  COLLECT_APPLICATION="${COLLECT_APPLICATION:-true}"
  COLLECT_INFRASTRUCTURE="${COLLECT_INFRASTRUCTURE:-true}"
  COLLECT_AUDIT="${COLLECT_AUDIT:-false}"
  CONFIGURE_UI_PLUGIN="${CONFIGURE_UI_PLUGIN:-true}"
  S3_REGION="${S3_REGION:-us-east-1}"
  S3_ENDPOINT="${S3_ENDPOINT:-https://s3.${S3_REGION}.amazonaws.com}"

  [ -n "${S3_BUCKET}" ] || die "S3 bucket name is required"
  [ -n "${S3_REGION}" ] || die "AWS region is required"
  [ -n "${AWS_ACCESS_KEY_ID}" ] || die "AWS access key ID is required"
  [ -n "${AWS_SECRET_ACCESS_KEY}" ] || die "AWS secret access key is required"
  [ -n "${LOKI_SIZE}" ] || die "LokiStack size is required"
  if [ "${COLLECT_APPLICATION}" != "true" ] && \
     [ "${COLLECT_INFRASTRUCTURE}" != "true" ] && \
     [ "${COLLECT_AUDIT}" != "true" ]; then
    die "Select at least one log type to collect"
  fi
}

verify_operators() {
  log "checking operators are installed"
  oc get crd lokistacks.loki.grafana.com >/dev/null 2>&1 || \
    die "Loki Operator CRD not found - install Loki Operator first"
  oc get crd clusterlogforwarders.observability.openshift.io >/dev/null 2>&1 || \
    die "Cluster Logging Operator CRD not found - install Logging Operator first"
  oc get deployment cluster-logging-operator -n "${LOGGING_NS}" >/dev/null 2>&1 || \
    log "warning: cluster-logging-operator deployment not found in ${LOGGING_NS}"

  if [ "${CONFIGURE_UI_PLUGIN}" = "true" ]; then
    oc get crd uiplugins.observability.openshift.io >/dev/null 2>&1 || \
      die "UIPlugin CRD not found - install Cluster Observability Operator (COO) first"
  fi
}

ensure_namespace() {
  local ns="$1"
  if ! oc get namespace "$ns" >/dev/null 2>&1; then
    log "creating namespace ${ns}"
    oc create namespace "$ns"
  else
    log "namespace ${ns} exists"
  fi
  oc label namespace "$ns" openshift.io/cluster-monitoring=true --overwrite
  oc annotate namespace "$ns" openshift.io/node-selector="" --overwrite
  oc label namespace "$ns" \
    pod-security.kubernetes.io/enforce=privileged \
    pod-security.kubernetes.io/audit=privileged \
    pod-security.kubernetes.io/warn=privileged \
    security.openshift.io/scc.podSecurityLabelSync=false \
    --overwrite
}

create_loki_secret() {
  log "STEP 1: creating Loki S3 secret ${LOKI_SECRET_NAME} in ${LOKI_NS}"
  oc -n "${LOKI_NS}" delete secret "${LOKI_SECRET_NAME}" --ignore-not-found
  oc -n "${LOKI_NS}" create secret generic "${LOKI_SECRET_NAME}" \
    --from-literal=region="${S3_REGION}" \
    --from-literal=bucketnames="${S3_BUCKET}" \
    --from-literal=access_key_id="${AWS_ACCESS_KEY_ID}" \
    --from-literal=access_key_secret="${AWS_SECRET_ACCESS_KEY}" \
    --from-literal=endpoint="${S3_ENDPOINT}"
  log "secret created: oc get secret ${LOKI_SECRET_NAME} -n ${LOKI_NS}"
}

apply_lokistack() {
  log "STEP 2: creating LokiStack ${LOKI_STACK_NAME} (size=${LOKI_SIZE})"
  if ! oc apply -f - <<EOF
apiVersion: loki.grafana.com/v1
kind: LokiStack
metadata:
  name: ${LOKI_STACK_NAME}
  namespace: ${LOKI_NS}
spec:
  size: ${LOKI_SIZE}
  storageClassName: ${LOKI_STORAGE_CLASS}
  storage:
    schemas:
      - version: v13
        effectiveDate: "${LOKI_SCHEMA_DATE}"
    secret:
      name: ${LOKI_SECRET_NAME}
      type: s3
  tenants:
    mode: openshift-logging
EOF
  then
    die "failed to create LokiStack ${LOKI_STACK_NAME}"
  fi

  log "waiting for LokiStack CR to become Ready (timeout ${LOKI_WAIT_TIMEOUT})"
  if oc wait -n "${LOKI_NS}" "lokistack/${LOKI_STACK_NAME}" \
    --for=condition=Ready --timeout="${LOKI_WAIT_TIMEOUT}" 2>/dev/null; then
    log "LokiStack ${LOKI_STACK_NAME} is Ready"
  else
    log "warning: LokiStack not Ready yet - continuing"
  fi

  if [ "${WAIT_LOKI_PODS}" = "true" ]; then
    log "waiting for LokiStack pods (timeout ${WAIT_TIMEOUT})"
    oc wait -n "${LOKI_NS}" --for=condition=Ready pod \
      -l "app.kubernetes.io/instance=${LOKI_STACK_NAME}" --timeout="${WAIT_TIMEOUT}" || \
      log "warning: not all Loki pods Ready"
  fi
}

configure_rbac() {
  log "STEP 3: service account and RBAC for ${SA_NAME}"
  oc -n "${LOGGING_NS}" create serviceaccount "${SA_NAME}" --dry-run=client -o yaml | oc apply -f -

  local roles="" role
  [ "${COLLECT_APPLICATION}" = "true" ] && roles="collect-application-logs cluster-logging-write-application-logs ${roles}"
  [ "${COLLECT_INFRASTRUCTURE}" = "true" ] && roles="collect-infrastructure-logs cluster-logging-write-infrastructure-logs ${roles}"
  [ "${COLLECT_AUDIT}" = "true" ] && roles="collect-audit-logs cluster-logging-write-audit-logs ${roles}"

  for role in ${roles}; do
    log "binding cluster role ${role} to service account ${SA_NAME}"
    oc -n "${LOGGING_NS}" adm policy add-cluster-role-to-user "${role}" -z "${SA_NAME}" || \
      log "warning: could not bind ${role} (may already exist)"
  done
}

build_clf_input_refs() {
  local refs=""
  [ "${COLLECT_APPLICATION}" = "true" ] && refs="${refs}        - application
"
  [ "${COLLECT_INFRASTRUCTURE}" = "true" ] && refs="${refs}        - infrastructure
"
  [ "${COLLECT_AUDIT}" = "true" ] && refs="${refs}        - audit
"
  printf '%s' "${refs}"
}

apply_ui_plugin() {
  [ "${CONFIGURE_UI_PLUGIN}" = "true" ] || {
    log "skipping UIPlugin (CONFIGURE_UI_PLUGIN=${CONFIGURE_UI_PLUGIN})"
    return 0
  }

  UI_PLUGIN_NAME="logging"

  log "STEP 4: creating UIPlugin ${UI_PLUGIN_NAME} for Observe -> Logs"
  if ! oc apply -f - <<EOF
apiVersion: observability.openshift.io/v1alpha1
kind: UIPlugin
metadata:
  name: ${UI_PLUGIN_NAME}
spec:
  type: Logging
  logging:
    lokiStack:
      name: ${LOKI_STACK_NAME}
EOF
  then
    die "failed to apply UIPlugin ${UI_PLUGIN_NAME}"
  fi

  oc get "uiplugin/${UI_PLUGIN_NAME}" >/dev/null 2>&1 || \
    die "UIPlugin ${UI_PLUGIN_NAME} was not found after apply"
  log "UIPlugin ${UI_PLUGIN_NAME} created (LokiStack target: ${LOKI_STACK_NAME})"

  if oc wait "uiplugin/${UI_PLUGIN_NAME}" \
    --for=condition=Available --timeout="${WAIT_TIMEOUT}" 2>/dev/null; then
    log "UIPlugin ${UI_PLUGIN_NAME} is Available"
  elif oc wait "uiplugin/${UI_PLUGIN_NAME}" \
    --for=condition=Ready --timeout=60s 2>/dev/null; then
    log "UIPlugin ${UI_PLUGIN_NAME} is Ready"
  else
    log "warning: UIPlugin not Available yet - oc describe uiplugin ${UI_PLUGIN_NAME}"
  fi
}

apply_clusterlogforwarder() {
  local input_refs clf_manifest
  input_refs="$(build_clf_input_refs)"

  [ -n "${input_refs}" ] || die "no log inputs selected for ClusterLogForwarder pipeline"

  log "STEP 5: creating ClusterLogForwarder ${CLF_NAME} in namespace ${LOGGING_NS}"
  clf_manifest="$(cat <<EOF
apiVersion: observability.openshift.io/v1
kind: ClusterLogForwarder
metadata:
  name: ${CLF_NAME}
  namespace: ${LOGGING_NS}
spec:
  serviceAccount:
    name: ${SA_NAME}
  outputs:
    - name: default-lokistack
      type: lokiStack
      lokiStack:
        target:
          name: ${LOKI_STACK_NAME}
          namespace: ${LOKI_NS}
        authentication:
          token:
            from: serviceAccount
      tls:
        ca:
          key: service-ca.crt
          configMapName: openshift-service-ca.crt
  pipelines:
    - name: default-pipeline
      inputRefs:
${input_refs}
      outputRefs:
        - default-lokistack
EOF
)"

  echo "${clf_manifest}" | oc apply -f - || die "failed to apply ClusterLogForwarder ${CLF_NAME}"

  oc get -n "${LOGGING_NS}" "clusterlogforwarder/${CLF_NAME}" >/dev/null 2>&1 || \
    die "ClusterLogForwarder ${CLF_NAME} was not found after apply"
  log "ClusterLogForwarder ${CLF_NAME} created"

  if oc wait -n "${LOGGING_NS}" "clusterlogforwarder/${CLF_NAME}" \
    --for=condition=Ready --timeout="${WAIT_TIMEOUT}" 2>/dev/null; then
    log "ClusterLogForwarder ${CLF_NAME} is Ready"
  else
    log "warning: CLF not Ready yet - oc describe clusterlogforwarder ${CLF_NAME} -n ${LOGGING_NS}"
  fi
}

print_summary() {
  echo
  echo "=== Configuration complete ==="
  echo "  Secret    : ${LOKI_SECRET_NAME} (${LOKI_NS})"
  echo "  LokiStack : ${LOKI_STACK_NAME} (${LOKI_NS}) size=${LOKI_SIZE}"
  echo "  UIPlugin  : ${UI_PLUGIN_NAME} (type=Logging, lokiStack=${LOKI_STACK_NAME})"
  echo "  CLF       : ${CLF_NAME} (${LOGGING_NS})"
  echo
  echo "Verify:"
  echo "  oc get secret ${LOKI_SECRET_NAME} -n ${LOKI_NS}"
  echo "  oc get lokistack ${LOKI_STACK_NAME} -n ${LOKI_NS}"
  echo "  oc get uiplugin ${UI_PLUGIN_NAME}"
  echo "  oc get clusterlogforwarder ${CLF_NAME} -n ${LOGGING_NS}"
  echo "  oc get pods -n ${LOGGING_NS} -l app.kubernetes.io/component=collector"
  echo
}

main() {
  if [ "${NON_INTERACTIVE}" != "true" ]; then
    collect_user_input
  else
    require_cmd oc
    validate_inputs
  fi

  validate_inputs
  verify_operators

  ensure_namespace "${LOKI_NS}"
  ensure_namespace "${LOGGING_NS}"

  create_loki_secret
  apply_lokistack
  configure_rbac
  apply_ui_plugin
  apply_clusterlogforwarder

  print_summary
}

main "$@"
