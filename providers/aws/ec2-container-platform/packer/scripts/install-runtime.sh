#!/usr/bin/env bash
set -Eeuo pipefail

export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y --no-install-recommends \
  awscli \
  ca-certificates \
  curl \
  gnupg \
  jq \
  python3 \
  snapd \
  unzip

install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

# shellcheck disable=SC1091
. /etc/os-release
UBUNTU_CODENAME="${UBUNTU_CODENAME:-$VERSION_CODENAME}"
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME} stable" \
  > /etc/apt/sources.list.d/docker.list

apt-get update
apt-get install -y --no-install-recommends \
  containerd.io \
  docker-buildx-plugin \
  docker-ce \
  docker-ce-cli \
  docker-compose-plugin

systemctl enable docker.service
systemctl enable containerd.service
systemctl start docker.service

# Ubuntu's AWS images commonly ship SSM Agent as a snap. Ensure it is present
# and enabled so newly launched ASG instances can receive SSM Run Command.
if ! snap list amazon-ssm-agent >/dev/null 2>&1; then
  snap install amazon-ssm-agent --classic
fi
systemctl enable snap.amazon-ssm-agent.amazon-ssm-agent.service
systemctl restart snap.amazon-ssm-agent.amazon-ssm-agent.service
SSM_AGENT_VERSION="$(snap list amazon-ssm-agent | awk 'NR == 2 { print $2 }')"
if [[ -z "$SSM_AGENT_VERSION" ]] || ! dpkg --compare-versions "$SSM_AGENT_VERSION" ge "3.3.2746.0"; then
  echo "SSM Agent $SSM_AGENT_VERSION is older than the required 3.3.2746.0 for ENV_VAR interpolation." >&2
  exit 1
fi

# Install the boot-time production deployment reconciler and target cleanup hooks.
: "${SERVICE_NAME:?Packer must provide SERVICE_NAME}"
install -m 0750 -o root -g root /tmp/ecp-reconcile.sh /usr/local/sbin/ecp-reconcile.sh
install -m 0750 -o root -g root /tmp/ecp-deregister-targets.sh /usr/local/sbin/ecp-deregister-targets.sh
cat > /etc/ecp-reconcile.env <<EOF
SERVICE_NAME=$SERVICE_NAME
SSM_PARAMETER_ROOT=/ec2-container-platform/services/$SERVICE_NAME
EOF
chmod 0600 /etc/ecp-reconcile.env
chown root:root /etc/ecp-reconcile.env
install -m 0644 -o root -g root /tmp/ecp-reconcile.service /etc/systemd/system/ecp-reconcile.service

# Install the fixed, root-owned SSM deployment entrypoint and its helpers.
: "${AWS_REGION:?Packer must provide AWS_REGION}"
[[ "$SERVICE_NAME" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "Invalid SERVICE_NAME." >&2; exit 2; }
[[ "$AWS_REGION" =~ ^[a-z]{2}(-gov)?-[a-z]+-[0-9]+$ ]] || { echo "Invalid AWS_REGION." >&2; exit 2; }
install -d -o root -g root -m 0755 /usr/local/lib/ecp-deploy /usr/local/share/ecp-deploy
install -m 0750 -o root -g root /tmp/ecp-deploy.sh /usr/local/sbin/ecp-deploy
install -m 0750 -o root -g root /tmp/ecp-deploy-application.sh /usr/local/lib/ecp-deploy/application.sh
install -m 0750 -o root -g root /tmp/ecp-deploy-health-sync.sh /usr/local/lib/ecp-deploy/health-sync.sh
install -m 0750 -o root -g root /tmp/ecp-deploy-cleanup.sh /usr/local/lib/ecp-deploy/cleanup.sh
install -m 0644 -o root -g root /tmp/ecp-deploy-compose.yml /usr/local/share/ecp-deploy/docker-compose.yml
cat > /etc/ecp-deploy.env <<EOF
SERVICE_NAME=$SERVICE_NAME
AWS_REGION=$AWS_REGION
EOF
chmod 0600 /etc/ecp-deploy.env
chown root:root /etc/ecp-deploy.env

# Install the fail-closed active-slot readiness agent.
id -u ecp-health >/dev/null 2>&1 || useradd --system --home-dir /nonexistent --shell /usr/sbin/nologin ecp-health
install -d -o root -g ecp-health -m 0750 /var/lib/ecp-health-agent
install -d -o root -g root -m 0755 /usr/local/lib/ecp-health-agent
install -m 0644 -o root -g root /tmp/ecp-health-agent.py /usr/local/lib/ecp-health-agent/health_agent.py
install -m 0644 -o root -g root /tmp/ecp-health-agent.service /etc/systemd/system/ecp-health-agent.service
cat > /etc/ecp-health-agent.env <<'EOF'
ECP_HEALTH_AGENT_LISTEN_HOST=0.0.0.0
ECP_HEALTH_AGENT_LISTEN_PORT=9000
ECP_HEALTH_AGENT_BLUE_PORT=6060
ECP_HEALTH_AGENT_GREEN_PORT=6061
ECP_HEALTH_AGENT_APP_HEALTH_PATH=/healthz
ECP_HEALTH_AGENT_PATH=/health/ready
ECP_HEALTH_AGENT_STATE_FILE=/var/lib/ecp-health-agent/active-slot
ECP_HEALTH_AGENT_TIMEOUT_SECONDS=2
EOF
chmod 0640 /etc/ecp-health-agent.env
chown root:ecp-health /etc/ecp-health-agent.env
systemctl daemon-reload
systemctl enable ecp-health-agent.service
systemctl start ecp-health-agent.service
systemctl enable ecp-reconcile.service
docker --version
docker compose version
docker buildx version
aws --version
amazon-ssm-agent -version

apt-get clean
rm -rf /var/lib/apt/lists/*
