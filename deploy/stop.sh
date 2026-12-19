#!/bin/sh
ssh -p 2222 "${HELIOS_USER:-s409331}@helios.cs.ifmo.ru" sh -se <<'REMOTE'
cd "$HOME/soa/lab4/runtime"
test "$(stat -f '%u:%Lp' .)" = "$(id -u):700"
for service in gateway mule haproxy booking-b booking-a consul person ticket config-discovery; do
    pkill -L -F "run/$service.pid" 2>/dev/null || true
done
REMOTE
