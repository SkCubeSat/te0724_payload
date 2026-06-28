#!/bin/sh
set -eu

IFACE="enxd8478fbb68d6"
ADDR="192.168.1.50/24"

ip link set "$IFACE" up

if ! ip addr show dev "$IFACE" | grep -q "192.168.1.50/24"; then
    ip addr add "$ADDR" dev "$IFACE"
fi
