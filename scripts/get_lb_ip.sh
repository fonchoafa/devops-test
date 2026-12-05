#!/usr/bin/env bash
#
# get_lb_ip.sh - print the public IP of the deployed application.
#
# Cloud Run services have no dedicated public IP. Traffic enters through the
# global external load balancer, so the "public IP" of the app is the reserved
# global address attached to the LB's forwarding rules (Terraform resource
# google_compute_global_address.lb).
#
# Usage:   scripts/get_lb_ip.sh <environment> [--check]
#          scripts/get_lb_ip.sh prod
#          scripts/get_lb_ip.sh prod --check     # also GET /health through the LB
#
# Environments: dev | staging | prod
#   prod  -> address "<NAME_PREFIX>-ip"          (the currently deployed stack)
#   other -> address "<NAME_PREFIX>-<env>-ip"    (what a dev/staging stack would create)
#
# Overridable via environment variables:
#   PROJECT_ID   GCP project            (default: devops-test-516703)
#   NAME_PREFIX  resource name prefix   (default: php-nginx-app)
#   LOG_FILE     log path               (default: <repo>/logs/get_lb_ip.log)
#   GCLOUD       gcloud executable      (default: gcloud.cmd on Windows, else gcloud)
#
# Output:  the IP on stdout (nothing else). Logs go to stderr and LOG_FILE.
# Exit codes: 0 ok | 2 usage | 3 missing dependency | 4 not authenticated
#             5 address not found | 6 invalid IP returned | 7 health check failed

set -Eeuo pipefail   # fail on errors, unset variables and pipe failures

PROJECT_ID="${PROJECT_ID:-devops-test-516703}"
NAME_PREFIX="${NAME_PREFIX:-php-nginx-app}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${LOG_FILE:-$SCRIPT_DIR/../logs/get_lb_ip.log}"
ENV_NAME="-"
CHECK=false

# On Windows (Git Bash) the "gcloud" wrapper can fail to find Python, while
# gcloud.cmd uses the SDK's bundled Python. Elsewhere plain gcloud is correct.
if [[ -z "${GCLOUD:-}" ]]; then
  if command -v gcloud.cmd >/dev/null 2>&1; then GCLOUD=gcloud.cmd; else GCLOUD=gcloud; fi
fi

mkdir -p "$(dirname "$LOG_FILE")"

# Timestamped log line to stderr and the log file (stdout stays clean for the IP).
log() {
  local level="$1"; shift
  printf '%s [%s] [%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$ENV_NAME" "$level" "$*" \
    | tee -a "$LOG_FILE" >&2
}

# Log an error and exit with a specific code.
die() {
  local code="$1"; shift
  log ERROR "$*"
  exit "$code"
}

# Catch any unexpected failure, report the line, keep the original exit code.
trap 'rc=$?; log ERROR "unexpected failure at line $LINENO (exit $rc)"; exit $rc' ERR

# Print the header comment (everything up to the first non-comment line).
usage() {
  awk 'NR > 2 && /^#/ { sub(/^# ?/, ""); print; next } NR > 2 { exit }' "${BASH_SOURCE[0]}"
  exit 2
}

# ---- arguments --------------------------------------------------------------
[[ $# -ge 1 ]] || usage
for arg in "$@"; do
  case "$arg" in
    -h|--help) usage ;;
    --check)   CHECK=true ;;
    dev|staging|prod) ENV_NAME="$arg" ;;
    *) log ERROR "unknown argument: $arg"; usage ;;
  esac
done
[[ "$ENV_NAME" != "-" ]] || usage

# prod keeps the original resource name; other environments get a suffix.
if [[ "$ENV_NAME" == "prod" ]]; then
  ADDRESS_NAME="${NAME_PREFIX}-ip"
else
  ADDRESS_NAME="${NAME_PREFIX}-${ENV_NAME}-ip"
fi

log INFO "looking up global address '$ADDRESS_NAME' in project '$PROJECT_ID' (using $GCLOUD)"

# ---- preflight checks -------------------------------------------------------
command -v "$GCLOUD" >/dev/null 2>&1 \
  || die 3 "gcloud CLI not found. Install: https://cloud.google.com/sdk/docs/install"
if $CHECK; then
  command -v curl >/dev/null 2>&1 || die 3 "curl is required for --check"
fi

ERR_FILE="$(mktemp)"
trap 'rm -f "$ERR_FILE"' EXIT

# Real gcloud errors are logged, not hidden.
ACCOUNT="$("$GCLOUD" auth list --filter=status:ACTIVE --format='value(account)' \
           2>"$ERR_FILE" | tr -d '\r' || true)"
if [[ -z "$ACCOUNT" ]]; then
  [[ -s "$ERR_FILE" ]] && log ERROR "gcloud said: $(tr '\r\n' ' ' < "$ERR_FILE")"
  die 4 "no active gcloud account. Run: gcloud auth login"
fi
log INFO "authenticated as $ACCOUNT"

# ---- lookup ------------------------------------------------------------------
if ! IP="$("$GCLOUD" compute addresses describe "$ADDRESS_NAME" \
            --global --project "$PROJECT_ID" \
            --format='value(address)' 2>"$ERR_FILE" | tr -d '\r')"; then
  log ERROR "gcloud said: $(tr '\r\n' ' ' < "$ERR_FILE")"
  die 5 "address '$ADDRESS_NAME' not found. Has 'terraform apply' run for '$ENV_NAME'?"
fi

# Sanity-check the answer: must look like an IPv4 address.
[[ "$IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || die 6 "unexpected value returned: '$IP'"
log INFO "load balancer IP: $IP"

# ---- optional end-to-end check -------------------------------------------------
if $CHECK; then
  # -k: the default certificate is self-signed; --retry: new LBs take minutes to propagate.
  STATUS="$(curl -ksS -o /dev/null -w '%{http_code}' --max-time 10 \
            --retry 5 --retry-delay 5 --retry-all-errors "https://$IP/health" || true)"
  [[ "$STATUS" == "200" ]] || die 7 "health check https://$IP/health returned HTTP '${STATUS:-none}'"
  log INFO "health check passed (HTTP 200)"
fi

printf '%s\n' "$IP"
