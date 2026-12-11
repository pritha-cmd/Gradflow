#!/usr/bin/env bash
# Usage: sudo testbed/dumbbell.sh up RATE_MBIT DELAY_MS [LIMIT_PKTS]
#        sudo testbed/dumbbell.sh down
# Idempotent: "up" tears down any old state first.
set -euo pipefail
source "$(dirname "$0")/common.sh"

down() {
  ip netns del $NS_SND 2>/dev/null || true   # deleting the netns also removes its veth
  ip netns del $NS_RCV 2>/dev/null || true
}

up() {
  local rate=$1 delay=$2 limit=${3:-100}
  down
  ip netns add $NS_SND
  ip netns add $NS_RCV
  # A veth pair is a virtual cable: one end in each namespace.
  ip link add veth_snd type veth peer name veth_rcv
  ip link set veth_snd netns $NS_SND
  ip link set veth_rcv netns $NS_RCV
  ip -n $NS_SND addr add $IP_SND/24 dev veth_snd
  ip -n $NS_RCV addr add $IP_RCV/24 dev veth_rcv
  ip -n $NS_SND link set lo up;  ip -n $NS_SND link set veth_snd up
  ip -n $NS_RCV link set lo up;  ip -n $NS_RCV link set veth_rcv up

  # Turn off offloads: otherwise the kernel hands the qdisc giant "super-packets"
  # (GSO/TSO), so rate/queue behavior doesn't match real 1500-byte packets.
  for side in "$NS_SND veth_snd" "$NS_RCV veth_rcv"; do
    set -- $side
    ip netns exec $1 ethtool -K $2 gso off tso off gro off 2>/dev/null || true
  done

  # Bottleneck on the sender's egress (the data direction), two qdiscs stacked:
  #  1) netem (root): adds one-way propagation delay
  #  2) tbf (child): token bucket filter, the rate limiter, with a finite queue
  # The queue lives in tbf. "limit" is its byte capacity, derived from LIMIT_PKTS * 1500.
  local limit_bytes=$((limit * 1500))
  ip netns exec $NS_SND tc qdisc add dev veth_snd root handle 1: netem delay ${delay}ms limit 100000
  ip netns exec $NS_SND tc qdisc add dev veth_snd parent 1:1 handle 10: \
      tbf rate ${rate}mbit burst 16k limit ${limit_bytes}
  echo "up: ${rate} Mbit/s, ${delay} ms one-way delay, queue ${limit} pkts"
}

case "${1:-}" in
  up)   up "${2:?rate Mbit}" "${3:?delay ms}" "${4:-100}" ;;
  down) down; echo "down" ;;
  *)    echo "usage: $0 up RATE_MBIT DELAY_MS [LIMIT_PKTS] | down"; exit 1 ;;
esac
