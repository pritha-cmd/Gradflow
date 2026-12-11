#!/usr/bin/env bash
# Usage: sudo testbed/verify_dumbbell.sh RATE_MBIT DELAY_MS [LIMIT_PKTS]
# RATE check (PASS/FAIL): UDP flood at 2x target; receiver rx_bytes over an 8 s window
#   must be within 5% of target. UDP has no congestion control, so this measures the shaper only.
# RTT check (PASS/FAIL): ping avg within max(5%, 1 ms) of the netem delay.
# TCP phase (info only): single-flow utilization vs queue/BDP ratio.
set -euo pipefail
cd "$(dirname "$0")/.."
source testbed/common.sh
RATE=${1:?rate Mbit}; DELAY=${2:?delay ms}; LIMIT=${3:-100}
testbed/dumbbell.sh up "$RATE" "$DELAY" "$LIMIT"
trap 'ip netns pids $NS_RCV 2>/dev/null | xargs -r kill 2>/dev/null || true' EXIT

ip netns exec $NS_SND ping -c 3 -W 5 -q $IP_RCV >/dev/null   # warm-up: first ping includes ARP
read rmin ravg rmax rmdev < <(ip netns exec $NS_SND ping -c 20 -i 0.2 -q $IP_RCV \
                              | awk -F'[ /]' '/^rtt/ {print $7,$8,$9,$10}')

rx() { ip netns exec $NS_RCV cat /sys/class/net/veth_rcv/statistics/rx_bytes; }
ip netns exec $NS_RCV iperf3 -s -D >/dev/null
sleep 0.5

WIRE=0
window() {   # extra args go to the iperf3 client; result in $WIRE (Mbit/s)
  ip netns exec $NS_SND iperf3 -c $IP_RCV -t 12 "$@" >/dev/null &
  local pid=$!
  sleep 3
  local b0 t0 b1 t1
  b0=$(rx); t0=$(date +%s.%N)
  sleep 8
  b1=$(rx); t1=$(date +%s.%N)
  wait $pid || true
  WIRE=$(python3 -c "print(($b1-$b0)*8/($t1-$t0)/1e6)")
}
window -u -b $((2*RATE))M -l 1400; UDP=$WIRE
window;                              TCP=$WIRE

mkdir -p docs/data
python3 - "$RATE" "$DELAY" "$LIMIT" "$rmin" "$ravg" "$rmax" "$rmdev" "$UDP" "$TCP" <<'PY' | tee -a docs/data/testbed_verification.log
import sys, datetime
rate, delay, limit, rmin, ravg, rmax, rmdev, udp, tcp = map(float, sys.argv[1:])
bdp_pkts = rate*1e6/8*(delay/1000)/1500
print(f"--- {datetime.datetime.now(datetime.UTC):%F %T}Z dumbbell {rate:g} Mbit/s, {delay:g} ms, queue {limit:g} pkts")
print(f"RTT min/avg/max/mdev = {rmin:.2f}/{ravg:.2f}/{rmax:.2f}/{rmdev:.2f} ms")
rate_ok = abs(udp-rate)/rate <= 0.05
rtt_ok  = abs(ravg-delay) <= max(0.05*delay, 1.0)
print(f"RATE (UDP flood) target {rate:.1f} measured {udp:.2f} Mbit/s (err {100*(udp-rate)/rate:+.1f}%)  {'PASS' if rate_ok else 'FAIL'}")
print(f"RTT  target {delay:.1f} measured avg {ravg:.2f} ms (abs err {ravg-delay:+.2f} ms)  {'PASS' if rtt_ok else 'FAIL'}")
print(f"(info) single TCP flow: {tcp:.2f} Mbit/s = {100*tcp/rate:.0f}% of rate; queue/BDP = {limit/bdp_pkts:.2f}")
sys.exit(0 if rate_ok and rtt_ok else 1)
PY
