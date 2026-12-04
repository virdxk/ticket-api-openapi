#!/bin/sh
set -e
umask 077

release=$(cd "$(dirname "$0")" && pwd)
run=$HOME/soa/lab3/run
logs=$release/logs
tls=$release/tls
public=$HOME/public_html
java11=${LAB3_JAVA11:-/usr/local/openjdk11/bin/java}
java_app=${LAB3_JAVA:-/usr/local/openjdk21/bin/java}
haproxy=${LAB3_HAPROXY:-/usr/local/sbin/haproxy}
keytool=${java11%/*}/keytool
mkdir -p "$run" "$logs" "$tls"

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
export TLS_STORE_PASSWORD=soa-lab3-tls
export TLS_CERT="$tls/server.crt"
export SERVICES_TRUSTSTORE="file:$tls/truststore.p12"

"$keytool" -J-Xmx64m -genkeypair -alias soa -keyalg RSA -keysize 2048 -validity 365 \
    -dname 'CN=localhost' -ext 'SAN=DNS:localhost,IP:127.0.0.1' \
    -keystore "$tls/keystore.p12" -storetype PKCS12 -storepass "$TLS_STORE_PASSWORD"
"$keytool" -J-Xmx64m -exportcert -alias soa -rfc -file "$TLS_CERT" \
    -keystore "$tls/keystore.p12" -storepass "$TLS_STORE_PASSWORD"
"$keytool" -J-Xmx64m -importcert -noprompt -alias soa -file "$TLS_CERT" \
    -keystore "$tls/truststore.p12" -storetype PKCS12 -storepass "$TLS_STORE_PASSWORD"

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

start_callee() {
    start_https "$1" "$java_app" "$2" -jar "$release/$1-service-boot.war" \
        --eureka.instance.ip-address=127.0.0.1 "--eureka.instance.secure-port=$2" \
        --eureka.instance.secure-port-enabled=true --eureka.instance.non-secure-port-enabled=false
}

cloud=$release/cloud-infra.jar
start_java config "$java11" 41395 -jar "$cloud" --spring.profiles.active=config
start_java discovery "$java11" 41396 -jar "$cloud" --spring.profiles.active=discovery
sleep 15

start_callee ticket 41390
start_callee person 41391
start_https booking-a "$java_app" 41392 -jar "$release/booking-service-boot.war" \
    --server.tomcat.max-keep-alive-requests=1
start_https booking-b "$java_app" 41397 -jar "$release/booking-service-boot.war" \
    --server.tomcat.max-keep-alive-requests=1
start haproxy "$haproxy" -db -f "$release/haproxy.cfg"
start_https gateway "$java11" 41393 "-Djavax.net.ssl.trustStore=$tls/truststore.p12" \
    -Djavax.net.ssl.trustStoreType=PKCS12 "-Djavax.net.ssl.trustStorePassword=$TLS_STORE_PASSWORD" \
    -jar "$cloud" --spring.profiles.active=gateway

umask 022
for service in ticket-service person-service booking-service; do
    mkdir -p "$public/$service"
    install -m 644 "$release/index.php" "$release/.htaccess" "$TLS_CERT" "$public/$service/"
done
mkdir -p "$public/lab3"
rsync -rp --chmod=D755,F644 "$release/client/" "$public/lab3/"
echo "lab3: https://se.ifmo.ru/~$DB_USER/lab3/; logs: $logs"
