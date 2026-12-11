#!/usr/bin/env bash
# Usage: sudo testbed/verify_dumbbell.sh RATE_MBIT DELAY_MS
# Checks: (1) wire rate through the shaper, from receiver interface byte counters,
#         (2) RTT from ping. TCP goodput is printed for information only.
# Tolerances: rate within 5%; RTT within max(5%, 1 ms). The 1 ms floor reflects measured
# timer jitter on this host (docs/ENVIRONMENT.md); netem delays cannot be more accurate.
set -euo pipefail
cd "$(dirname "$0")/.."
source testbed/common.sh
RATE=${1:?rate Mbit}; DELAY=${2:?delay ms}
testbed/dumbbell.sh up "$RATE" "$DELAY" 100

rtt=$(ip netns exec $NS_SND ping -c 20 -i 0.2 -q $IP_RCV | awk -F'/' '/^rtt/ {print $5}')

rx() { ip netns exec $NS_RCV cat /sys/class/net/veth_rcv/statistics/rx_bytes; }
ip netns exec $NS_RCV iperf3 -s -1 -D >/dev/null
sleep 0.5
ip netns exec $NS_SND iperf3 -c $IP_RCV -t 12 -J > /tmp/gf_iperf.json &
sleep 3                                   # skip slow start
b0=$(rx); t0=$(date +%s.%N)
sleep 8
b1=$(rx); t1=$(date +%s.%N)
wait
good=$(python3 -c 'import json; print(json.load(open("/tmp/gf_iperf.json"))["end"]["sum_received"]["bits_per_second"])')

mkdir -p docs/data
python3 - "$RATE" "$DELAY" "$rtt" "$b0" "$b1" "$t0" "$t1" "$good" <<'PY' | tee -a docs/data/testbed_verification.log
import sys, datetime
rate, delay, rtt, b0, b1, t0, t1, good = map(float, sys.argv[1:])
wire = (b1 - b0) * 8 / (t1 - t0) / 1e6
print(f"--- {datetime.datetime.utcnow():%F %T}Z  dumbbell target {rate:g} Mbit/s, {delay:g} ms")
print(f"wire rate  target {rate:.1f}  measured {wire:.2f} Mbit/s  (err {100*(wire-rate)/rate:+.1f}%)")
print(f"RTT        target {delay:.1f}  measured {rtt:.2f} ms      (abs err {rtt-delay:+.2f} ms)")
print(f"(info) TCP goodput {good/1e6:.2f} Mbit/s = {100*good/1e6/wire:.1f}% of wire rate")
ok = abs(wire-rate)/rate <= 0.05 and abs(rtt-delay) <= max(0.05*delay, 1.0)
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
PY
