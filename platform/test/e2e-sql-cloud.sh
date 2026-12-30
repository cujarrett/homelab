#!/usr/bin/env bash
#
# Public-cloud Sql end-to-end test.
#
# Creates a real RDS database and writes a row from an Api, signed in with the pod's identity.
# Then it deletes everything, closes the firewall and checks AWS has nothing left.
#
# It needs the switch in cluster/kyverno/public-cloud-sql.yaml, and stops if that is off.
#
# Usage:
#   ./platform/test/e2e-sql-cloud.sh  # ~20 min, a few cents

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NS="platform-e2e"
SQL="e2e-cloud-db"
API="e2e-cloud-sql-api"
MANIFEST="$SCRIPT_DIR/manifests/sql-cloud.yaml"
FIREWALL="platform-sql"
PORT=18084
export AWS_REGION="us-east-1"
SG=""
FORWARD_PID=""

REPORT_TITLE="PUBLIC-CLOUD SQL E2E REPORT"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

# Pinned, so switching context during the run can't send a delete to another cluster.
kubectl() { command kubectl --context prod-a "$@"; }

check() { # phase name command... -> PASS when the command exits 0
  local phase=$1 name=$2; shift 2
  if "$@" >/dev/null 2>&1; then record "$phase" "$name" PASS ""; else record "$phase" "$name" FAIL ""; fi
}

stop() { # name detail -> for a preflight check that nothing after it can survive
  record preflight "$1" FAIL "$2"; report; exit 1
}

ready() { # kind name
  [[ "$(kubectl get "$1" "$2" -n "$NS" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)" == "True" ]]
}

gone() { # kind name -> a failed lookup is not proof, so only NotFound counts
  local out
  out=$(kubectl get "$1" "$2" -n "$NS" 2>&1) && return 1
  grep -q "NotFound" <<< "$out"
}

aws_empty() { # aws arguments... -> AWS answered, and with nothing
  local out
  out=$(aws "$@" --output text) && [[ -z "$out" || "$out" == "None" ]]
}

binding() { # key
  kubectl get secret "$API-sql" -n "$NS" -o json | python3 -c \
    'import base64,json,sys; print(base64.b64decode(json.load(sys.stdin)["data"].get(sys.argv[1], "")).decode())' "$1"
}

# kubectl drops a port-forward now and then, so each try starts it again if needed.
wrote_a_row() {
  if ! kill -0 "${FORWARD_PID:-0}" 2>/dev/null || [[ -z "$FORWARD_PID" ]]; then
    command kubectl --context prod-a port-forward "svc/$API" -n "$NS" "$PORT:80" --address 127.0.0.1 >/dev/null 2>&1 &
    FORWARD_PID=$!
    sleep 3
  fi
  local page
  page=$(curl -sf "http://127.0.0.1:$PORT/")
  grep -q 'wrote row' <<< "$page"
}

# Removes every address the firewall admits. With none, nothing on the internet can connect.
close_firewall() {
  local rules
  rules=$(aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$SG" \
    --query 'SecurityGroupRules[?!IsEgress].SecurityGroupRuleId' --output text) || return 1
  [[ -z "$rules" ]] && return 0
  # shellcheck disable=SC2086 # one argument per rule
  aws ec2 revoke-security-group-ingress --group-id "$SG" --security-group-rule-ids $rules >/dev/null
}

set_provider() { # 0 or 1
  kubectl patch deploymentruntimeconfig worker-nodes-idle --type=merge \
    -p "{\"spec\":{\"deploymentTemplate\":{\"spec\":{\"replicas\":$1}}}}" >/dev/null
}

# Runs on every exit, including Ctrl-C and a failed check.
# The provider stays awake while a database is left, because only it can delete one.
cleanup() {
  [[ -n "${FORWARD_PID:-}" ]] && kill "$FORWARD_PID" 2>/dev/null
  close_firewall || echo "WARNING: could not close the $FIREWALL firewall. Check it in the AWS console."
  kubectl delete -f "$MANIFEST" --ignore-not-found --wait=false >/dev/null 2>&1
  # The Sql first. Until it is gone, Crossplane can still make a database for it.
  if wait_until 900 gone sqls.platform.local.lab "$SQL" && wait_until 900 gone instances.rds.aws.m.upbound.io "$SQL"; then
    set_provider 0
    kubectl delete namespace "$NS" --ignore-not-found --wait=false >/dev/null
  else
    echo "WARNING: the RDS database is still there and still bills. See docs/runbooks/kill-switches.md."
  fi
}

# ---------------------------------------------------------------------------
echo "== Phase 0: preflight"
kubectl get --raw /readyz >/dev/null || stop "cluster answers" "no answer from prod-a"
aws sts get-caller-identity >/dev/null || stop "AWS CLI signed in" "run: export AWS_PROFILE=admin"
record preflight "AWS CLI signed in" PASS ""
kubectl get namespace "$NS" >/dev/null 2>&1 && stop "namespace free" "$NS already exists - is another e2e running?"
record preflight "namespace free" PASS ""

# A dry run asks the policy without creating anything.
kubectl create namespace "$NS" >/dev/null || stop "namespace created" ""
kubectl label namespace "$NS" platform.local.lab/workloads=true istio-injection=enabled >/dev/null
if ! ASKED=$(kubectl apply --dry-run=server -f "$MANIFEST" 2>&1); then
  kubectl delete namespace "$NS" --wait=false >/dev/null
  stop "public-cloud Sql is switched on" "$ASKED"
fi
record preflight "public-cloud Sql is switched on" PASS ""
trap cleanup EXIT

for other in default kube-system; do
  DENIED=$(sed "s/namespace: $NS/namespace: $other/" "$MANIFEST" | kubectl apply --dry-run=server -f - 2>&1)
  if grep -q "turned off for everyone" <<< "$DENIED"; then
    record preflight "refused in $other" PASS ""
  else
    record preflight "refused in $other" FAIL "$DENIED"
  fi
done

# ---------------------------------------------------------------------------
echo "== Phase 1: firewall"
SG=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=$FIREWALL" --query 'SecurityGroups[0].GroupId' --output text)
if [[ "$SG" == "None" ]]; then
  SG=$(aws ec2 create-security-group --group-name "$FIREWALL" \
    --description "Who may reach a public-cloud Sql. Empty when unused." --query GroupId --output text)
fi
[[ "$SG" == sg-* ]] || stop "firewall exists" "no security group id"
HOME_IP=$(curl -sf https://checkip.amazonaws.com)
close_firewall || stop "old firewall rules removed" ""
if aws ec2 authorize-security-group-ingress --group-id "$SG" --protocol tcp --port 5432 --cidr "$HOME_IP/32" >/dev/null; then
  record firewall "admits this address only" PASS ""
else
  stop "firewall admits this address" ""
fi
kubectl patch environmentconfig aws-platform-config --type=merge -p "{\"data\":{\"sqlSecurityGroupId\":\"$SG\"}}" >/dev/null

# ---------------------------------------------------------------------------
echo "== Phase 2: create (RDS takes ~10 min)"
set_provider 1
check create "RDS provider awake" kubectl wait --for=condition=Healthy provider.pkg.crossplane.io/provider-aws-rds --timeout=180s
kubectl apply -f "$MANIFEST" >/dev/null
check create "Sql Ready" wait_until 1200 ready sqls.platform.local.lab "$SQL"
check create "Api Ready" wait_until 300 ready apis.platform.local.lab "$API"

# ---------------------------------------------------------------------------
echo "== Phase 3: contract"
check contract "app connects to localhost" test "$(binding host)" = "127.0.0.1"
check contract "binding exists" kubectl get secret "$API-sql" -n "$NS"
check contract "binding holds no password" test -z "$(binding password)"
check contract "app wrote a row to RDS" wait_until 180 wrote_a_row

# ---------------------------------------------------------------------------
echo "== Phase 4: teardown (RDS takes ~5 min)"
kill "$FORWARD_PID" 2>/dev/null
FORWARD_PID=""
kubectl delete -f "$MANIFEST" --wait=false >/dev/null
check teardown "Api deleted" wait_until 300 gone apis.platform.local.lab "$API"
check teardown "RDS instance deleted" wait_until 1200 gone instances.rds.aws.m.upbound.io "$SQL"
check teardown "Sql deleted" wait_until 300 gone sqls.platform.local.lab "$SQL"
check teardown "firewall closed" close_firewall
check teardown "AWS has no database" aws_empty rds describe-db-instances \
  --query "DBInstances[?DBName=='${SQL//-/_}'].DBInstanceIdentifier"
check teardown "AWS has no role" aws_empty iam list-roles --path-prefix /crossplane/ \
  --query "Roles[?contains(RoleName, '$NS')].RoleName"
kubectl delete namespace "$NS" --wait=false >/dev/null
check teardown "namespace deleted" wait_until 300 gone namespace "$NS"

report
(( FAILURES == 0 ))
