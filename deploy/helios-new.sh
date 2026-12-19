#!/bin/sh
set -eu
umask 077

cd "$HOME/soa/lab4/runtime"
dist=$(pwd -P)
run=$dist/run
logs=$dist/logs
tls=$HOME/soa/lab4/tls
public=$HOME/public_html
java11=${LAB3_JAVA11:-/usr/local/openjdk11/bin/java}
java_app=${LAB3_JAVA:-/usr/local/openjdk21/bin/java}
java_mule=${LAB4_MULE_JAVA:-/usr/local/openjdk17/bin/java}
mule_home=${LAB4_MULE_HOME:-$dist/mule-standalone-4.9.0}
haproxy=${LAB3_HAPROXY:-$HOME/soa/lab3/tools/haproxy}
consul=${LAB3_CONSUL:-$dist/consul-bin}
keytool=${java11%/*}/keytool
mkdir -p "$run" "$logs" "$tls" "$dist/consul"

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
test -n "$DB_PASSWORD"
export DB_PASSWORD
export GOMAXPROCS=1 SPRING_DATASOURCE_HIKARI_MINIMUM_IDLE=1 SPRING_DATASOURCE_HIKARI_MAXIMUM_POOL_SIZE=2

export CONFIG_SERVER_URL=http://127.0.0.1:41395
export EUREKA_URL=$CONFIG_SERVER_URL/eureka/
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
    sh "$dist/install-mule.sh" "$mule_home"
fi
# The bundled JS engine cannot evaluate scheduler expressions on Helios. Use Mule defaults.
if [ -f "$mule_home/conf/scheduler-pools.conf" ]; then
    mv "$mule_home/conf/scheduler-pools.conf" "$dist/scheduler-pools.conf.orig"
fi
install -m 600 "$dist/mule-bridge-1.0.0-mule-application.jar" "$mule_home/apps/"
"$haproxy" -c -f "$dist/haproxy.cfg"

start() (
    name=$1
    shift
    case "$name" in
        ticket|person|booking-a|booking-b) ;;
        *) unset DB_PASSWORD ;;
    esac
    daemon -f -p "$run/$name.child" -P "$run/$name.pid" -o "$logs/$name.log" "$@"
)

wait_for() {
    for attempt in $(jot 60); do
        if curl -fs --max-time 3 --cacert "$TLS_CERT" "$1" | grep -q "$2"; then
            return 0
        fi
        sleep 2
    done
    echo "Timeout waiting for $1. Check $logs" >&2
    exit 1
}

start_java() {
    name=$1
    java=$2
    port=$3
    shift 3
    start "$name" "$java" -Xms16m -Xmx96m -Xss512k -XX:+UseSerialGC \
        -XX:ReservedCodeCacheSize=24m -XX:CompressedClassSpaceSize=24m -XX:MaxDirectMemorySize=24m \
        -XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=1 "$@" \
        --server.address=127.0.0.1 "--server.port=$port" --server.tomcat.threads.max=6 \
        --server.tomcat.threads.min-spare=1 --server.tomcat.max-connections=80
}

start_https() {
    start_java "$@" --server.ssl.enabled=true "--server.ssl.key-store=file:$tls/keystore.p12" \
        --server.ssl.key-store-type=PKCS12 "--server.ssl.key-store-password=$TLS_STORE_PASSWORD"
}

start_eureka_client() {
    service=$1
    https_port=$2
    start_https "$service" "$java_app" "$https_port" -jar "$dist/$service-service-boot.war" \
        --eureka.instance.ip-address=127.0.0.1 "--eureka.instance.secure-port=$https_port" \
        --eureka.instance.secure-port-enabled=true --eureka.instance.non-secure-port-enabled=false
}

cloud=$dist/cloud-infra.jar
start_java config-discovery "$java11" 41395 -jar "$cloud" --spring.profiles.active=config,discovery
start consul "$consul" agent -server -bootstrap-expect=1 -bind=127.0.0.1 -client=127.0.0.1 \
    "-data-dir=$dist/consul" "-http-port=$CONSUL_HTTP_PORT" "-dns-port=$CONSUL_DNS_PORT" \
    "-server-port=${LAB3_CONSUL_RPC_PORT:-41402}" "-serf-lan-port=${LAB3_CONSUL_LAN_PORT:-41403}" \
    -serf-wan-port=-1 -grpc-port=-1 '-hcl=ports { grpc_tls = -1 }'
wait_for "$CONFIG_SERVER_URL/ticket-service/default" '"propertySources"'
wait_for "http://127.0.0.1:$CONSUL_HTTP_PORT/v1/status/leader" '127.0.0.1:'

start_eureka_client ticket 41390
start_eureka_client person 41391
start_https booking-a "$java_app" 41392 -jar "$dist/booking-service-boot.war" \
    --server.tomcat.max-keep-alive-requests=1
start_https booking-b "$java_app" 41397 -jar "$dist/booking-service-boot.war" \
    --server.tomcat.max-keep-alive-requests=1
start haproxy "$haproxy" -db -f "$dist/haproxy.cfg"
start_https gateway "$java11" 41393 "-Djavax.net.ssl.trustStore=$tls/truststore.p12" \
    -Djavax.net.ssl.trustStoreType=PKCS12 "-Djavax.net.ssl.trustStorePassword=$TLS_STORE_PASSWORD" \
    -Dhystrix.threadpool.default.coreSize=3 -jar "$cloud" --spring.profiles.active=gateway \
    --management.endpoints.web.exposure.include=health,info,loggers

start mule "$java_mule" -Xms32m -Xmx320m -XX:ActiveProcessorCount=1 -XX:+UseSerialGC \
    -XX:TieredStopAtLevel=1 -XX:ReservedCodeCacheSize=48m -XX:CompressedClassSpaceSize=48m \
    "-Dmule.home=$mule_home" "-Dmule.base=$mule_home" \
    -Dmule.bootstrap.container.wrapper.class=org.mule.runtime.module.boot.internal.MuleContainerBasicWrapper \
    -Dlab4.mule.port=41404 "-Dlab4.truststore=$tls/truststore.p12" "-Dlab4.tls.password=$TLS_STORE_PASSWORD" \
    --module-path "$mule_home/lib/boot" --add-modules java.se,org.mule.runtime.jpms.utils,com.fasterxml.jackson.core \
    --add-opens java.base/java.lang=org.mule.runtime.jpms.utils \
    --add-opens java.base/java.lang.reflect=org.mule.runtime.jpms.utils \
    --add-opens java.base/java.lang.invoke=org.mule.runtime.jpms.utils \
    --add-opens java.sql/java.sql=org.mule.runtime.jpms.utils \
    --module org.mule.boot/org.mule.runtime.module.reboot.MuleContainerBootstrap

for path in ticket-service/tickets person-service/persons booking-service/booking/bookings; do
    wait_for "$GATEWAY_URL/$path?size=1" '"items"'
done

umask 022
for service in ticket-service person-service booking-service stats; do
    mkdir -p "$public/$service"
    install -m 644 "$dist/index.php" "$dist/.htaccess" "$TLS_CERT" "$public/$service/"
done
for proxy in "$public/lab3/stats/index.php" "$public/haproxy-stats.php"; do
    if [ -f "$proxy" ]; then
        sed -i '' 's|127\.0\.0\.1:43318/stats|127.0.0.1:41398/stats|g' "$proxy"
    fi
done
mkdir -p "$public/lab4"
rsync -rp --chmod=D755,F644 "$dist/client/" "$public/lab4/"
if [ -d "$public/lab3" ]; then
    rsync -rp --chmod=D755,F644 "$dist/client/" "$public/lab3/"
fi
echo "lab4: https://se.ifmo.ru/~$DB_USER/lab4/; logs: $logs"
