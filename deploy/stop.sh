#!/bin/sh
ssh -p 2222 s412939@helios.cs.ifmo.ru sh <<'REMOTE'
for service in gateway mule soap-gateway haproxy booking-b booking-a consul person-b person ticket-b ticket discovery config; do
    pkill -L -F "$HOME/soa/lab4/run/$service.pid" 2>/dev/null || true
done
REMOTE
