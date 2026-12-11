#!/usr/bin/env bash
# Usage: sudo testbed/incast.sh up N RATE_MBIT [LIMIT_PKTS]   |   sudo testbed/incast.sh down
# N sender namespaces + 1 receiver, joined by a bridge in a "switch" namespace.
# Bottleneck = switch port 'pr' (egress toward receiver): tbf with a LIMIT_PKTS-packet queue.
# Addresses: receiver 10.20.0.2, sender i = 10.20.0.(10+i).
set -euo pipefail
source "$(dirname "$0")/common.sh"
SW=gfi_sw; RC=gfi_r

down() { for ns in $(ip netns list | awk '{print $1}' | grep '^gfi_' || true); do ip netns del "$ns"; done; }

nooff() { ip netns exec "$1" ethtool -K "$2" gso off tso off gro off >/dev/null 2>&1 || true; }

up() {
  local n=$1 rate=$2 limit=${3:-50}
  down
  ip netns add $SW; ip netns add $RC
  ip -n $SW link add br0 type bridge
  ip -n $SW link set br0 up; ip -n $SW link set lo up; ip -n $RC link set lo up
  # receiver <-> switch port pr
  ip link add e0 netns $RC type veth peer name pr netns $SW
  ip -n $RC addr add 10.20.0.2/24 dev e0
  ip -n $RC link set e0 up
  ip -n $SW link set pr master br0; ip -n $SW link set pr up
  nooff $RC e0; nooff $SW pr
  for i in $(seq 1 "$n"); do
    ip netns add gfi_s$i; ip -n gfi_s$i link set lo up
    ip link add e0 netns gfi_s$i type veth peer name p$i netns $SW
    ip -n gfi_s$i addr add 10.20.0.$((10+i))/24 dev e0
    ip -n gfi_s$i link set e0 up
    ip -n $SW link set p$i master br0; ip -n $SW link set p$i up
    nooff gfi_s$i e0; nooff $SW p$i
  done
  # Bottleneck: only the switch->receiver egress is shaped. limit = queue capacity in bytes.
  ip netns exec $SW tc qdisc add dev pr root tbf rate ${rate}mbit burst 16k limit $((limit*1500))
  echo "up: $n senders, bottleneck ${rate} Mbit/s, queue ${limit} pkts"
}

case "${1:-}" in
  up)   up "${2:?N}" "${3:?rate Mbit}" "${4:-50}" ;;
  down) down; echo down ;;
  *)    echo "usage: $0 up N RATE_MBIT [LIMIT_PKTS] | down"; exit 1 ;;
esac
