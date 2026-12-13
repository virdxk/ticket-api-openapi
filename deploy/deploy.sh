#!/bin/sh
set -e
cd "$(dirname "$0")/.."
H=s412939@helios.cs.ifmo.ru
dist=soa/lab4

mvn clean package -DskipTests
mvn -f mule-bridge/pom.xml clean package -DskipTests
export VITE_API_BASE=${VITE_API_BASE:-https://se.ifmo.ru/~s412939}
if [ -f client/package-lock.json ]; then
    (cd client && npm ci && npm run build)
else
    (cd client && npm install && npm run build)
fi

ssh -p 2222 $H "umask 077; mkdir -p $dist"
rsync -az -e 'ssh -p 2222' \
    cloud-infra/target/cloud-infra.jar \
    ticket-service/target/ticket-service-boot.war \
    person-service/target/person-service-boot.war \
    booking-service/target/booking-service-boot.war \
    mule-bridge/target/mule-bridge-1.0.0-mule-application.jar \
    deploy/install-mule.sh deploy/helios-new.sh deploy/haproxy.cfg deploy/proxy/index.php deploy/proxy/.htaccess \
    $H:$dist/
rsync -az -e 'ssh -p 2222' client/dist/ $H:$dist/client/
ssh -p 2222 $H sh $dist/helios-new.sh
