#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."

account=${HELIOS_USER:-s412939}
host=$account@${HELIOS_HOST:-helios.cs.ifmo.ru}
port=${HELIOS_SSH_PORT:-2222}
case $port in ''|*[!0-9]*) echo "Invalid SSH port: $port" >&2; exit 1 ;; esac

mvn clean package
export VITE_API_BASE="${VITE_API_BASE:-https://se.ifmo.ru/~$account}"
(cd client && npm ci --registry=https://registry.npmjs.org --replace-registry-host=always && npm run build)

release=$(ssh -p "$port" "$host" 'umask 077; mkdir -p soa/lab3/releases && mktemp -d soa/lab3/releases/release.XXXXXXXX')
case $release in soa/lab3/releases/release.*) ;; *) echo "Unexpected release path: $release" >&2; exit 1 ;; esac
case ${release#soa/lab3/releases/release.} in ''|*[!A-Za-z0-9]*)
    echo "Unexpected release name: $release" >&2
    exit 1
esac
rsync -az -e "ssh -p $port" \
    cloud-infra/target/cloud-infra.jar \
    ticket-service/target/ticket-service-boot.war \
    person-service/target/person-service-boot.war \
    booking-service/target/booking-service-boot.war \
    deploy/lab3/helios.sh deploy/lab3/haproxy.cfg deploy/lab3/proxy.php deploy/proxy/.htaccess \
    "$host:$release/"
rsync -az -e "ssh -p $port" client/dist/ "$host:$release/client/"
ssh -p "$port" "$host" "sh '$release/helios.sh'"
