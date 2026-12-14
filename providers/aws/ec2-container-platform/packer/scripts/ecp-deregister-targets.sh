#!/usr/bin/env bash
# Best-effort deregistration of manually managed application target groups at shutdown.
set -Eeuo pipefail
# shellcheck disable=SC1091
source /etc/ecp-reconcile.env
IMDS=http://169.254.169.254/latest
TOKEN="$(curl -fsS --connect-timeout 2 --max-time 5 -X PUT "$IMDS/api/token" -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')"
imds() { curl -fsS --connect-timeout 2 --max-time 5 -H "X-aws-ec2-metadata-token: $TOKEN" "$IMDS/$1"; }
AWS_REGION="$(imds meta-data/placement/region)"
INSTANCE_ID="$(imds meta-data/instance-id)"
export AWS_REGION
for suffix in public-blue-target-group-arn public-green-target-group-arn internal-blue-target-group-arn internal-green-target-group-arn; do
  ARN="$(aws ssm get-parameter --region "$AWS_REGION" --name "$SSM_PARAMETER_ROOT/runtime/$suffix" --query Parameter.Value --output text 2>/dev/null || true)"
  if [[ "$ARN" == arn:aws:elasticloadbalancing:*:targetgroup/* ]]; then
    aws elbv2 deregister-targets --region "$AWS_REGION" --target-group-arn "$ARN" --targets "Id=$INSTANCE_ID" || true
  fi
done
