#!/bin/bash
set -euo pipefail

exec > >(tee -a /var/log/hw10-startup.log) 2>&1

export DEBIAN_FRONTEND=noninteractive

METADATA="http://metadata.google.internal/computeMetadata/v1"

getmeta() {
    curl -fsS \
        -H "Metadata-Flavor: Google" \
        "$METADATA/instance/attributes/$1"
}

ROLE=$(getmeta hw10-role)
PROJECT=$(getmeta hw10-project)
BUCKET=$(getmeta hw10-bucket)
CODE_BUCKET=$(getmeta hw10-code-bucket)
INSTANCE=$(getmeta hw10-instance)
SECRET=$(getmeta hw10-secret)
TOPIC=$(getmeta hw10-topic)
SUBSCRIPTION=$(getmeta hw10-subscription)

ZONE=$(curl -fsS \
    -H "Metadata-Flavor: Google" \
    "$METADATA/instance/zone" | awk -F/ '{print $NF}')

echo "Starting HW10 setup: role=$ROLE zone=$ZONE"

apt-get update
apt-get install -y \
    python3 python3-venv python3-pip \
    curl ca-certificates

mkdir -p /opt/hw10

id hw10app >/dev/null 2>&1 || \
    useradd --system \
    --home-dir /opt/hw10 \
    --shell /usr/sbin/nologin hw10app

TOKEN=$(curl -fsS \
    -H "Metadata-Flavor: Google" \
    "$METADATA/instance/service-accounts/default/token" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["access_token"])')

if [ "$ROLE" = "web" ]; then
    FILES="server.py db.py setup_schema.py show_rows.py requirements.txt"
    ENTRYPOINT="server.py"
else
    FILES="reporter.py failover_client.py http-client requirements.txt"
    ENTRYPOINT="reporter.py"
fi

for FILE in $FILES; do
    curl -fsS \
        --retry 15 \
        --retry-delay 5 \
        --retry-all-errors \
        -H "Authorization: Bearer $TOKEN" \
        "https://storage.googleapis.com/storage/v1/b/$CODE_BUCKET/o/$FILE?alt=media" \
        -o "/opt/hw10/$FILE"
done

unset TOKEN

python3 -m venv /opt/hw10/.venv

if [ "$ROLE" = "web" ]; then
    /opt/hw10/.venv/bin/pip install \
        -r /opt/hw10/requirements.txt
else
    /opt/hw10/.venv/bin/pip install \
        'google-cloud-pubsub>=2.23,<3'

    chmod +x /opt/hw10/http-client
fi

/opt/hw10/.venv/bin/pip freeze \
    > /opt/hw10/installed-versions.txt

cat > /etc/hw10.env <<ENV
PROJECT_ID=$PROJECT
BUCKET=$BUCKET
INSTANCE_CONNECTION_NAME=$INSTANCE
DB_SECRET=$SECRET
DB_NAME=hw10db
TOPIC=$TOPIC
SUBSCRIPTION=$SUBSCRIPTION
PORT=8080
ZONE=$ZONE
ENV

chmod 644 /etc/hw10.env

chown -R hw10app:hw10app /opt/hw10

cat > "/etc/systemd/system/hw10-$ROLE.service" <<UNIT
[Unit]
Description=CS528 HW10 $ROLE service
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=0

[Service]
Type=simple
User=hw10app
WorkingDirectory=/opt/hw10
EnvironmentFile=/etc/hw10.env
ExecStart=/opt/hw10/.venv/bin/python /opt/hw10/$ENTRYPOINT
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable "hw10-$ROLE.service"
systemctl restart "hw10-$ROLE.service"

echo "HW10 startup script completed"
