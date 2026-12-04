#!/bin/sh
set -e
cd "$(dirname "$0")/.."
H=s412939@helios.cs.ifmo.ru

mvn clean package -DskipTests
export VITE_API_BASE="${VITE_API_BASE:-https://se.ifmo.ru/~s412939}"
if [ -f client/package-lock.json ]; then
    (cd client && npm ci --registry=https://registry.npmjs.org && npm run build)
else
    (cd client && npm install && npm run build)
fi

release=$(ssh -p 2222 "$H" 'umask 077; mkdir -p soa/lab3/releases && mktemp -d soa/lab3/releases/release.XXXXXXXX')
case ${release#soa/lab3/releases/release.} in "$release"|''|*[!A-Za-z0-9]*)
    echo "Unexpected release path: $release" >&2
    exit 1
esac
rsync -az -e 'ssh -p 2222' \
    cloud-infra/target/cloud-infra.jar \
    ticket-service/target/ticket-service-boot.war \
    person-service/target/person-service-boot.war \
    booking-service/target/booking-service-boot.war \
    deploy/helios.sh deploy/haproxy.cfg deploy/proxy/index.php deploy/proxy/.htaccess \
    "$H:$release/"
rsync -az -e 'ssh -p 2222' client/dist/ "$H:$release/client/"
ssh -p 2222 "$H" "sh '$release/helios.sh'"
