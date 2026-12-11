#!/usr/bin/env bash
# Usage: sudo testbed/verify_dumbbell.sh RATE_MBIT DELAY_MS
# Brings up the dumbbell, measures RTT and TCP throughput, checks against targets.
set -euo pipefail
cd "$(dirname "$0")/.."
source testbed/common.sh
RATE=${1:?rate Mbit}; DELAY=${2:?delay ms}
testbed/dumbbell.sh up "$RATE" "$DELAY" 100

# RTT: delay is only on the sender->receiver direction, so expect RTT ~ DELAY ms.
rtt=$(ip netns exec $NS_SND ping -c 20 -i 0.2 -q $IP_RCV | awk -F'/' '/^rtt/ {print $5}')

# Throughput: 10 s TCP, discard the first 2 s (slow start).
ip netns exec $NS_RCV iperf3 -s -1 -D >/dev/null
sleep 0.5
bps=$(ip netns exec $NS_SND iperf3 -c $IP_RCV -t 10 -O 2 -J | python3 -c \
  'import json,sys; print(json.load(sys.stdin)["end"]["sum_received"]["bits_per_second"])')

python3 - "$RATE" "$DELAY" "$rtt" "$bps" <<'PY'
import sys
rate, delay, rtt, bps = map(float, sys.argv[1:])
mbps = bps / 1e6
print(f"target rate {rate:.1f} Mbit/s, measured {mbps:.2f}  (err {100*(mbps-rate)/rate:+.1f}%)")
print(f"target RTT  {delay:.1f} ms,     measured {rtt:.2f}  (err {100*(rtt-delay)/delay:+.1f}%)")
ok = abs(mbps - rate) / rate <= 0.05 and abs(rtt - delay) / delay <= 0.05
print("PASS" if ok else "FAIL (outside 5%)")
sys.exit(0 if ok else 1)
PY
