#!/bin/sh
set -e
umask 077

release=$(cd "$(dirname "$0")" && pwd)
run=$release/run
logs=$release/logs
tls=$release/tls
public=$HOME/public_html
java11=${LAB3_JAVA11:-/usr/local/openjdk11/bin/java}
java_app=${LAB3_JAVA:-/usr/local/openjdk21/bin/java}
java_mule=${LAB4_MULE_JAVA:-/usr/local/openjdk17/bin/java}
mule_home=${LAB4_MULE_HOME:-$release/mule-standalone-4.9.0}
haproxy=${LAB3_HAPROXY:-/usr/local/sbin/haproxy}
consul=${LAB3_CONSUL:-consul}
keytool=${java11%/*}/keytool
mkdir -p "$run" "$logs" "$tls" "$release/consul"

export DB_URL=jdbc:postgresql://pg:5432/studs
DB_USER=$(id -un)
export DB_USER
DB_PASSWORD=${DB_PASSWORD:-$(awk -v user="$DB_USER" '
    /^[ \t]*(#|$)/ { next }
    {
        delete fields
        n = 1
        for (i = 1; i <= length($0); i++) {
            c = substr($0, i, 1)
            if (c == "\\") fields[n] = fields[n] substr($0, ++i, 1)
            else if (c == ":") n++
            else fields[n] = fields[n] c
        }
        if (n >= 5 && (fields[1] == "pg" || fields[1] == "*") && (fields[2] == "5432" || fields[2] == "*") &&
            (fields[3] == "studs" || fields[3] == "*") && (fields[4] == user || fields[4] == "*")) {
            print fields[5]
            exit
        }
    }
' "${PGPASSFILE:-$HOME/.pgpass}")}
export DB_PASSWORD

export CONFIG_SERVER_URL=http://127.0.0.1:41395
export EUREKA_URL=http://127.0.0.1:41396/eureka/
export GATEWAY_URL=https://127.0.0.1:41393
export BOOKING_URL=https://127.0.0.1:41394
export MULE_URL=http://127.0.0.1:41404
export CONSUL_HTTP_PORT=${LAB3_CONSUL_HTTP_PORT:-41400}
export CONSUL_DNS_PORT=${LAB3_CONSUL_DNS_PORT:-41401}
export TLS_STORE_PASSWORD=soa-lab3-tls
export TLS_CERT="$tls/server.crt"
export SERVICES_TRUSTSTORE="file:$tls/truststore.p12"

if [ ! -f "$tls/keystore.p12" ]; then
    rm -f "$tls/truststore.p12"
    "$keytool" -J-Xmx64m -genkeypair -alias soa -keyalg RSA -keysize 2048 -validity 365 \
        -dname 'CN=localhost' -ext 'SAN=DNS:localhost,IP:127.0.0.1' \
        -keystore "$tls/keystore.p12" -storetype PKCS12 -storepass "$TLS_STORE_PASSWORD"
fi
"$keytool" -J-Xmx64m -exportcert -alias soa -rfc -file "$TLS_CERT" \
    -keystore "$tls/keystore.p12" -storepass "$TLS_STORE_PASSWORD"
if [ ! -f "$tls/truststore.p12" ]; then
    "$keytool" -J-Xmx64m -importcert -noprompt -alias soa -file "$TLS_CERT" \
        -keystore "$tls/truststore.p12" -storetype PKCS12 -storepass "$TLS_STORE_PASSWORD"
fi

if [ ! -d "$mule_home/lib/boot" ]; then
    sh "$release/install-mule.sh" "$mule_home"
fi
install -m 600 "$release/mule-bridge-1.0.0-mule-application.jar" "$mule_home/apps/"

start() {
    name=$1
    shift
    daemon -f -P "$run/$name.pid" -o "$logs/$name.log" "$@"
}

start_java() {
    name=$1
    java=$2
    port=$3
    shift 3
    start "$name" "$java" -Xms32m -Xmx128m -Xss512k -XX:+UseSerialGC \
        -XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2 "$@" \
        --server.address=127.0.0.1 "--server.port=$port" --server.tomcat.threads.max=20
}

start_https() {
    start_java "$@" --server.ssl.enabled=true "--server.ssl.key-store=file:$tls/keystore.p12" \
        --server.ssl.key-store-type=PKCS12 "--server.ssl.key-store-password=$TLS_STORE_PASSWORD"
}

start_eureka_client() {
    service=$1
    instance=$2
    https_port=$3
    shift 3
    start_https "$instance" "$java_app" "$https_port" -jar "$release/$service-service-boot.war" \
        --eureka.instance.ip-address=127.0.0.1 "--eureka.instance.secure-port=$https_port" \
        --eureka.instance.secure-port-enabled=true --eureka.instance.non-secure-port-enabled=false "$@"
}

cloud=$release/cloud-infra.jar
start_java config "$java11" 41395 -jar "$cloud" --spring.profiles.active=config
start_java discovery "$java11" 41396 -jar "$cloud" --spring.profiles.active=discovery
start consul "$consul" agent -server -bootstrap-expect=1 -bind=127.0.0.1 -client=127.0.0.1 \
    "-data-dir=$release/consul" "-http-port=$CONSUL_HTTP_PORT" "-dns-port=$CONSUL_DNS_PORT" \
    "-server-port=${LAB3_CONSUL_RPC_PORT:-41402}" "-serf-lan-port=${LAB3_CONSUL_LAN_PORT:-41403}" \
    -serf-wan-port=-1 -grpc-port=-1 '-hcl=ports { grpc_tls = -1 }'
sleep 15

start_eureka_client ticket ticket 41390
start_eureka_client ticket ticket-b 0 --eureka.instance.instance-id=ticket-b
start_eureka_client person person 41391
start_eureka_client person person-b 0 --eureka.instance.instance-id=person-b
start_https booking-a "$java_app" 41392 -jar "$release/booking-service-boot.war" \
    --server.tomcat.max-keep-alive-requests=1
start_https booking-b "$java_app" 41397 -jar "$release/booking-service-boot.war" \
    --server.tomcat.max-keep-alive-requests=1
start haproxy "$haproxy" -db -f "$release/haproxy.cfg"
start_gateway() {
    start_https "$1" "$java11" "$2" "-Djavax.net.ssl.trustStore=$tls/truststore.p12" \
        -Djavax.net.ssl.trustStoreType=PKCS12 "-Djavax.net.ssl.trustStorePassword=$TLS_STORE_PASSWORD" \
        -jar "$cloud" "--spring.profiles.active=$1" \
        --management.endpoints.web.exposure.include=health,info,loggers
}
start_gateway gateway 41393
start_gateway soap-gateway 41405

start mule "$java_mule" -Xms64m -Xmx384m -XX:ActiveProcessorCount=2 "-Dmule.home=$mule_home" "-Dmule.base=$mule_home" \
    -Dmule.bootstrap.container.wrapper.class=org.mule.runtime.module.boot.internal.MuleContainerBasicWrapper \
    -Dlab4.mule.port=41404 "-Dlab4.truststore=$tls/truststore.p12" "-Dlab4.tls.password=$TLS_STORE_PASSWORD" \
    --module-path "$mule_home/lib/boot" --add-modules java.se,org.mule.runtime.jpms.utils,com.fasterxml.jackson.core \
    --add-opens java.base/java.lang=org.mule.runtime.jpms.utils \
    --add-opens java.base/java.lang.reflect=org.mule.runtime.jpms.utils \
    --add-opens java.base/java.lang.invoke=org.mule.runtime.jpms.utils \
    --add-opens java.sql/java.sql=org.mule.runtime.jpms.utils \
    --module org.mule.boot/org.mule.runtime.module.reboot.MuleContainerBootstrap

umask 022
for service in ticket-service person-service booking-service stats; do
    mkdir -p "$public/$service"
    install -m 644 "$release/index.php" "$release/.htaccess" "$TLS_CERT" "$public/$service/"
done
rm -f "$release/haproxy-stats.php" "$public/haproxy-stats.php"
mkdir -p "$public/lab4"
rsync -rp --chmod=D755,F644 "$release/client/" "$public/lab4/"
echo "lab4: https://se.ifmo.ru/~$DB_USER/lab4/; logs: $logs"
