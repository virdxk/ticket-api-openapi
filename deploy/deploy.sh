#!/bin/sh
set -e
cd "$(dirname "$0")/.."
user=${HELIOS_USER:-s409331}
H=$user@helios.cs.ifmo.ru
dist=soa/lab4/runtime

mvn clean package -DskipTests
mvn -f mule-bridge/pom.xml clean package -DskipTests
export VITE_API_BASE=${VITE_API_BASE:-https://se.ifmo.ru/~$user}
if [ -f client/package-lock.json ]; then
    (cd client && npm ci && npm run build)
else
    (cd client && npm install && npm run build)
fi

ssh -p 2222 "$H" sh -se <<'REMOTE'
umask 077
mkdir -p soa/lab4
cd soa/lab4
if [ ! -d runtime ]; then
    ln -sfn "$(mktemp -d /var/tmp/soa-$(id -un)-lab4.XXXXXXXX)" runtime
fi
cd runtime
test "$(stat -f '%u:%Lp' .)" = "$(id -u):700"
for pid in run/*.pid; do
    if [ -s "$pid" ] && pgrep -L -F "$pid" >/dev/null; then
        echo "Lab 4 is running. Run sh deploy/stop.sh first." >&2
        exit 1
    fi
done
REMOTE

if ! ssh -p 2222 "$H" "test -x $dist/consul-bin"; then
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT
    archive=$scratch/consul.zip
    curl -fsSL https://releases.hashicorp.com/consul/2.1.1/consul_2.1.1_freebsd_amd64.zip -o "$archive"
    echo "61b8db8226862f4aa0df8f9db188a9009ffffd078e91a9ae6a675ee6d728d3d4  $archive" | shasum -a 256 -c -
    unzip -q "$archive" consul -d "$scratch"
    chmod 700 "$scratch/consul"
    rsync -az -e 'ssh -p 2222' "$scratch/consul" "$H:$dist/consul-bin"
fi
rsync -az -e 'ssh -p 2222' \
    cloud-infra/target/cloud-infra.jar \
    ticket-service/target/ticket-service-boot.war \
    person-service/target/person-service-boot.war \
    booking-service/target/booking-service-boot.war \
    mule-bridge/target/mule-bridge-1.0.0-mule-application.jar \
    deploy/install-mule.sh deploy/helios-new.sh deploy/haproxy.cfg deploy/proxy/index.php deploy/proxy/.htaccess \
    "$H:$dist/"
rsync -az -e 'ssh -p 2222' client/dist/ "$H:$dist/client/"
ssh -p 2222 "$H" sh "$dist/helios-new.sh"
