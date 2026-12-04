#!/bin/sh
set -eu
umask 077

release=$(cd "$(dirname "$0")" && pwd)
state=$HOME/soa/lab3
public=$HOME/public_html
services="ticket-service person-service booking-service"
mkdir -p "$state/run"

fail() {
    echo "lab3: $*" >&2
    exit 1
}

# Optional paths for software installed under the student account.
if [ -f "$state/settings.sh" ]; then
    # shellcheck source=/dev/null
    . "$state/settings.sh"
fi
java11=${LAB3_JAVA11:-/usr/local/openjdk11/bin/java}
java_app=${LAB3_JAVA:-/usr/local/openjdk21/bin/java}
keytool=${java11%/*}/keytool
haproxy=${LAB3_HAPROXY:-$(command -v haproxy || true)}
haproxy=${haproxy:-/usr/local/sbin/haproxy}
java_major() {
    [ -x "$1" ] || fail "Java is unavailable at $1"
    version=$("$1" -version 2>&1) || fail "Cannot run $1"
    printf '%s\n' "$version" | awk -F '"' '/version/ { split($2, parts, "."); print parts[1]; exit }'
}
[ "$(java_major "$java11")" = 11 ] || fail "$java11 must be Java 11"
[ "$(java_major "$java_app")" -ge 17 ] || fail "$java_app must be Java 17 or newer"
[ -x "$keytool" ] || fail "Keytool is unavailable at $keytool"
[ -x "$haproxy" ] || fail "HAProxy is unavailable at $haproxy"
for command in daemon curl rsync sockstat pgrep install; do
    command -v "$command" >/dev/null || fail "Missing command: $command"
done
for file in cloud-infra.jar ticket-service-boot.war person-service-boot.war booking-service-boot.war \
    haproxy.cfg index.php .htaccess client/index.html; do
    [ -s "$release/$file" ] || fail "Incomplete release: $file is missing"
done
export DB_URL=jdbc:postgresql://pg:5432/studs
DB_USER=$(id -un)
export DB_USER
if [ -z "${DB_PASSWORD:-}" ]; then
    pgpass=${PGPASSFILE:-$HOME/.pgpass}
    [ -r "$pgpass" ] || fail "Cannot read $pgpass"
    DB_PASSWORD=$(awk -v user="$DB_USER" '
        /^[ \t]*(#|$)/ { next }
        {
            n = 1; esc = 0; delete f; f[1] = ""
            for (i = 1; i <= length($0); i++) {
                c = substr($0, i, 1)
                if (esc) { f[n] = f[n] c; esc = 0; continue }
                if (c == "\\") { esc = 1; continue }
                if (c == ":") { n++; f[n] = ""; continue }
                f[n] = f[n] c
            }
            if (n >= 5 && (f[1] == "pg" || f[1] == "*") && (f[2] == "5432" || f[2] == "*") &&
                (f[3] == "studs" || f[3] == "*") && (f[4] == user || f[4] == "*")) {
                print f[5]
                exit
            }
        }
    ' "$pgpass")
fi
[ -n "$DB_PASSWORD" ] || fail "No pg:5432:studs password for $DB_USER"
export DB_PASSWORD

export CONFIG_SERVER_URL=http://127.0.0.1:41395
export EUREKA_URL=http://127.0.0.1:41396/eureka/
export GATEWAY_URL=https://127.0.0.1:41393
export BOOKING_URL=https://127.0.0.1:41394
export TLS_STORE_PASSWORD=soa-lab3-tls

prepare_tls() (
    [ ! -d "$release/tls" ] || exit 0
    temporary=$(mktemp -d "$release/.tls.XXXXXXXX") || exit 1
    trap 'rm -rf "$temporary"' 0
    trap 'exit 1' HUP INT TERM
    "$keytool" -J-Xmx64m -genkeypair -alias soa -keyalg RSA -keysize 2048 -validity 365 \
        -dname 'CN=localhost' -ext 'SAN=DNS:localhost,IP:127.0.0.1' \
        -keystore "$temporary/keystore.p12" -storetype PKCS12 -storepass "$TLS_STORE_PASSWORD"
    "$keytool" -J-Xmx64m -exportcert -alias soa -rfc -file "$temporary/server.crt" \
        -keystore "$temporary/keystore.p12" -storepass "$TLS_STORE_PASSWORD"
    "$keytool" -J-Xmx64m -importcert -noprompt -alias soa -file "$temporary/server.crt" \
        -keystore "$temporary/truststore.p12" -storetype PKCS12 -storepass "$TLS_STORE_PASSWORD"
    mv "$temporary" "$release/tls"
)

stop_pid() {
    case $1 in ''|*[!0-9]*|0|1) return 1 ;; esac
    kill -TERM "$1" 2>/dev/null || return 0
    attempts=0
    while [ "$attempts" -lt 15 ]; do
        kill -0 "$1" 2>/dev/null || return 0
        sleep 2
        attempts=$((attempts + 1))
    done
    kill -0 "$1" 2>/dev/null || return 0
    echo "lab3: PID $1 did not stop in 30 seconds" >&2
    return 1
}

stop_stack() {
    for service in gateway haproxy booking-b booking-a person ticket discovery config; do
        pidfile=$state/run/$service.pid
        [ -s "$pidfile" ] || continue
        pid=$(cat "$pidfile")
        # A stale PID file must not cause another process to be stopped.
        case $(ps -ww -p "$pid" -o command= 2>/dev/null || true) in
            *"soa-lab3-${service}["*) stop_pid "$pid" || return 1 ;;
        esac
        rm -f "$pidfile"
    done
}

start_job() {
    job=$1
    shift
    daemon -f -t "soa-lab3-$job" -P "$state/run/$job.pid" -o "$logs/$job.log" "$@"
}

start_java() {
    job=$1
    java=$2
    port=$3
    shift 3
    start_job "$job" "$java" -Xms32m -Xmx128m -Xss512k -XX:+UseSerialGC \
        -XX:TieredStopAtLevel=1 -XX:ActiveProcessorCount=2 "$@" \
        --server.address=127.0.0.1 "--server.port=$port" --server.tomcat.threads.max=20
}

start_tls_java() {
    start_java "$@" --server.ssl.enabled=true "--server.ssl.key-store=file:$tls/keystore.p12" \
        --server.ssl.key-store-type=PKCS12 "--server.ssl.key-store-password=$TLS_STORE_PASSWORD"
}

wait_ready() {
    name=$1
    url=$2
    case $url in
        https://*) set -- --cacert "$TLS_CERT" ;;
        *) set -- ;;
    esac
    tries=0
    while [ "$tries" -lt 45 ]; do
        if curl --noproxy '*' -fsS --max-time 2 "$@" "$url" >/dev/null 2>&1; then
            case $url in
                https://*)
                    if curl --noproxy '*' -fsS --max-time 2 "http://${url#https://}" >/dev/null 2>&1; then
                        echo "lab3: $name accepts unencrypted requests at $url" >&2
                        return 1
                    fi
                    ;;
            esac
            return 0
        fi
        tries=$((tries + 1))
        sleep 2
    done
    echo "lab3: $name did not answer at $url" >&2
    tail -n 25 "$logs/$name.log" >&2 || true
    return 1
}

start_stack() {
    build=$1
    logs=$build/logs
    tls=$build/tls
    TLS_CERT=$tls/server.crt
    SERVICES_TRUSTSTORE=file:$tls/truststore.p12
    export TLS_CERT SERVICES_TRUSTSTORE
    mkdir -p "$logs" || return 1
    cloud=$build/cloud-infra.jar
    start_java config "$java11" 41395 -jar "$cloud" --spring.profiles.active=config &&
    wait_ready config "$CONFIG_SERVER_URL/ticket-service/default" &&
    start_java discovery "$java11" 41396 -jar "$cloud" --spring.profiles.active=discovery &&
    wait_ready discovery "${EUREKA_URL}apps" &&
    start_tls_java ticket "$java_app" 41390 -jar "$build/ticket-service-boot.war" \
        --eureka.instance.ip-address=127.0.0.1 --eureka.instance.secure-port=41390 \
        --eureka.instance.secure-port-enabled=true --eureka.instance.non-secure-port-enabled=false &&
    wait_ready ticket 'https://127.0.0.1:41390/tickets?page=1&size=1' &&
    start_tls_java person "$java_app" 41391 -jar "$build/person-service-boot.war" \
        --eureka.instance.ip-address=127.0.0.1 --eureka.instance.secure-port=41391 \
        --eureka.instance.secure-port-enabled=true --eureka.instance.non-secure-port-enabled=false &&
    wait_ready person 'https://127.0.0.1:41391/persons?page=1&size=1' &&
    start_tls_java booking-a "$java_app" 41392 -jar "$build/booking-service-boot.war" \
        --server.tomcat.max-keep-alive-requests=1 &&
    wait_ready booking-a 'https://127.0.0.1:41392/booking/bookings?page=1&size=1' &&
    start_tls_java booking-b "$java_app" 41397 -jar "$build/booking-service-boot.war" \
        --server.tomcat.max-keep-alive-requests=1 &&
    wait_ready booking-b 'https://127.0.0.1:41397/booking/bookings?page=1&size=1' &&
    start_job haproxy "$haproxy" -db -f "$build/haproxy.cfg" &&
    wait_ready haproxy "$BOOKING_URL/booking/bookings?page=1&size=1" &&
    start_tls_java gateway "$java11" 41393 \
        "-Djavax.net.ssl.trustStore=$tls/truststore.p12" -Djavax.net.ssl.trustStoreType=PKCS12 \
        "-Djavax.net.ssl.trustStorePassword=$TLS_STORE_PASSWORD" \
        -jar "$cloud" --spring.profiles.active=gateway &&
    wait_ready gateway "$GATEWAY_URL/ticket-service/tickets?page=1&size=1" &&
    wait_ready gateway "$GATEWAY_URL/person-service/persons?page=1&size=1" &&
    wait_ready gateway "$GATEWAY_URL/booking-service/booking/bookings?page=1&size=1"
}

lock=$state/deploy.lock
previous=
legacy=
restarting=false
publishing=false
finish() {
    result=$?
    trap - 0 HUP INT TERM
    if [ "$result" -ne 0 ] && [ "$restarting" = true ]; then
        if [ "$publishing" = true ]; then
            for service in $services; do
                for file in index.php server.crt; do
                    saved=$release/$service.$file
                    if [ -f "$saved" ]; then
                        install -m 644 "$saved" "$public/$service/$file" || true
                    else
                        rm -f "$public/$service/$file"
                    fi
                done
            done
        fi
        echo "lab3: deploy failed, logs: $release/logs" >&2
        if stop_stack; then
            if [ -n "$previous" ] && [ -d "$previous/tls" ]; then
                start_stack "$previous" || echo "lab3: previous release restart failed" >&2
            elif [ -n "$previous" ]; then
                echo "lab3: previous release has no TLS configuration and was not restarted" >&2
            elif [ -n "$legacy" ] && [ -f "$HOME/soa/dist/helios.sh" ]; then
                sh "$HOME/soa/dist/helios.sh" || echo "lab3: legacy restart failed" >&2
            fi
        fi
    fi
    rmdir "$lock"
    exit "$result"
}
mkdir "$lock" || fail "Another deployment holds $lock"
trap finish 0
trap 'exit 1' HUP INT TERM

prepare_tls
for file in keystore.p12 truststore.p12 server.crt; do
    [ -s "$release/tls/$file" ] || fail "Incomplete release TLS material: $file is missing"
done
TLS_CERT="$release/tls/server.crt" "$haproxy" -c -f "$release/haproxy.cfg"
if [ -f "$state/current" ]; then previous=$(cat "$state/current"); fi
for service in ticket person booking; do
    pids=$(pgrep -u "$DB_USER" -f "catalina.base=$HOME/soa/tomcat-$service " || true)
    if [ -n "$pids" ]; then legacy="$legacy $pids"; fi
done
listeners=$(sockstat -46l -P tcp -p 41390-41397) || fail "Cannot check port availability"
foreign=$(printf '%s\n' "$listeners" | awk -v user="$DB_USER" 'NR > 1 && $1 != user')
[ -z "$foreign" ] || fail "Ports 41390–41397 are busy under another account"

for service in $services; do
    (umask 022; mkdir -p "$public/$service")
    for file in index.php server.crt; do
        if [ -f "$public/$service/$file" ]; then
            cp "$public/$service/$file" "$release/$service.$file"
        fi
    done
done
(umask 022; mkdir -p "$public/lab3")
restarting=true
stop_stack
for pid in $legacy; do stop_pid "$pid"; done
listeners=$(sockstat -46l -P tcp -p 41390-41397) || fail "Cannot check port availability"
listeners=$(printf '%s\n' "$listeners" | awk 'NR > 1')
[ -z "$listeners" ] || fail "Ports 41390–41397 are still busy"

start_stack "$release"
publishing=true
for service in $services; do
    route=$public/$service
    if [ ! -f "$route/.htaccess" ]; then install -m 644 "$release/.htaccess" "$route/.htaccess"; fi
    install -m 644 "$release/tls/server.crt" "$route/.lab3-server.$$.crt"
    mv -f "$route/.lab3-server.$$.crt" "$route/server.crt"
    install -m 644 "$release/index.php" "$route/.lab3-index.$$.php"
    mv -f "$route/.lab3-index.$$.php" "$route/index.php"
done
rsync -rp --chmod=D755,F644 "$release/client/" "$public/lab3/"
printf '%s\n' "$release" > "$state/current.new"
mv -f "$state/current.new" "$state/current"
restarting=false
echo "lab3: published https://se.ifmo.ru/~$DB_USER/lab3/; logs: $release/logs"
