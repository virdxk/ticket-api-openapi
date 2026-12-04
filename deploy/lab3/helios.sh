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
haproxy=${LAB3_HAPROXY:-$(command -v haproxy || true)}
haproxy=${haproxy:-/usr/local/sbin/haproxy}
java_major() {
    [ -x "$1" ] || fail "Java is unavailable at $1"
    version=$("$1" -version 2>&1) || fail "Cannot run $1"
    printf '%s\n' "$version" | awk -F '"' '/version/ { split($2, parts, "."); print parts[1]; exit }'
}
[ "$(java_major "$java11")" = 11 ] || fail "$java11 must be Java 11"
[ "$(java_major "$java_app")" -ge 17 ] || fail "$java_app must be Java 17 or newer"
[ -x "$haproxy" ] || fail "HAProxy is unavailable at $haproxy"
for command in daemon curl rsync sockstat pgrep install; do
    command -v "$command" >/dev/null || fail "Missing command: $command"
done
for file in cloud-infra.jar ticket-service-boot.war person-service-boot.war booking-service-boot.war \
    proxy.php .htaccess client/index.html; do
    [ -s "$release/$file" ] || fail "Incomplete release: $file is missing"
done
"$haproxy" -c -f "$release/haproxy.cfg"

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
export GATEWAY_URL=http://127.0.0.1:41393
export BOOKING_URL=http://127.0.0.1:41394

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

wait_ready() {
    tries=0
    while [ "$tries" -lt 45 ]; do
        if curl --noproxy '*' -fsS --max-time 2 "$2" >/dev/null 2>&1; then return 0; fi
        tries=$((tries + 1))
        sleep 2
    done
    echo "lab3: $1 did not answer at $2" >&2
    tail -n 25 "$logs/$1.log" >&2 || true
    return 1
}

start_stack() {
    build=$1
    logs=$build/logs
    mkdir -p "$logs" || return 1
    cloud=$build/cloud-infra.jar
    start_java config "$java11" 41395 -jar "$cloud" --spring.profiles.active=config &&
    wait_ready config "$CONFIG_SERVER_URL/ticket-service/default" &&
    start_java discovery "$java11" 41396 -jar "$cloud" --spring.profiles.active=discovery &&
    wait_ready discovery "${EUREKA_URL}apps" &&
    start_java ticket "$java_app" 41390 -jar "$build/ticket-service-boot.war" --eureka.instance.ip-address=127.0.0.1 &&
    wait_ready ticket 'http://127.0.0.1:41390/tickets?page=1&size=1' &&
    start_java person "$java_app" 41391 -jar "$build/person-service-boot.war" --eureka.instance.ip-address=127.0.0.1 &&
    wait_ready person 'http://127.0.0.1:41391/persons?page=1&size=1' &&
    start_java booking-a "$java_app" 41392 -jar "$build/booking-service-boot.war" &&
    wait_ready booking-a 'http://127.0.0.1:41392/booking/bookings?page=1&size=1' &&
    start_java booking-b "$java_app" 41397 -jar "$build/booking-service-boot.war" &&
    wait_ready booking-b 'http://127.0.0.1:41397/booking/bookings?page=1&size=1' &&
    start_job haproxy "$haproxy" -db -f "$build/haproxy.cfg" &&
    wait_ready haproxy "$BOOKING_URL/booking/bookings?page=1&size=1" &&
    start_java gateway "$java11" 41393 -jar "$cloud" --spring.profiles.active=gateway &&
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
                saved=$release/$service.index.php
                if [ -f "$saved" ]; then
                    install -m 644 "$saved" "$public/$service/index.php" || true
                else
                    rm -f "$public/$service/index.php"
                fi
            done
        fi
        echo "lab3: deploy failed, logs: $release/logs" >&2
        if stop_stack; then
            if [ -n "$previous" ]; then
                start_stack "$previous" || echo "lab3: previous release restart failed" >&2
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
    if [ -f "$public/$service/index.php" ]; then
        cp "$public/$service/index.php" "$release/$service.index.php"
    fi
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
    install -m 644 "$release/proxy.php" "$route/.lab3-index.$$.php"
    mv -f "$route/.lab3-index.$$.php" "$route/index.php"
done
rsync -rp --chmod=D755,F644 "$release/client/" "$public/lab3/"
printf '%s\n' "$release" > "$state/current.new"
mv -f "$state/current.new" "$state/current"
restarting=false
echo "lab3: published https://se.ifmo.ru/~$DB_USER/lab3/; logs: $release/logs"
