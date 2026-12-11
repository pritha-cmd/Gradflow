#!/usr/bin/env bash
# Usage: sudo testbed/verify_incast.sh N RATE_MBIT [LIMIT_PKTS]
# Checks: (1) every sender reaches the receiver; (2) N UDP floods, each offering RATE,
# so total offered = N x RATE: receiver rx_bytes over 8 s must be within 5% of RATE, and
# the drops must occur at the bottleneck queue (tc 'dropped' on pr). Cross-check: tbf Sent.
set -euo pipefail
cd "$(dirname "$0")/.."
source testbed/common.sh
N=${1:?N}; RATE=${2:?rate Mbit}; LIMIT=${3:-50}
testbed/incast.sh up "$N" "$RATE" "$LIMIT"
trap 'pkill iperf3 2>/dev/null || true' EXIT

for i in $(seq 1 "$N"); do
  ip netns exec gfi_s$i ping -c 3 -W 2 -q 10.20.0.2 >/dev/null || { echo "FAIL: s$i cannot reach receiver"; exit 1; }
  ip netns exec gfi_r iperf3 -s -p $((5200+i)) -D >/dev/null
done
sleep 0.5
rx()  { ip netns exec gfi_r cat /sys/class/net/e0/statistics/rx_bytes; }
tbf() { ip netns exec gfi_sw tc -s qdisc show dev pr | awk '/Sent/{print $2; exit}'; }
drp() { ip netns exec gfi_sw tc -s qdisc show dev pr | awk '/Sent/{gsub(",","",$7); print $7; exit}'; }
for i in $(seq 1 "$N"); do
  ip netns exec gfi_s$i iperf3 -c 10.20.0.2 -p $((5200+i)) -u -b ${RATE}M -l 1400 -t 12 >/dev/null &
done
sleep 3
r0=$(rx); s0=$(tbf); d0=$(drp); t0=$(date +%s.%N)
sleep 8
r1=$(rx); s1=$(tbf); d1=$(drp); t1=$(date +%s.%N)
wait
mkdir -p docs/data
python3 - "$N" "$RATE" "$LIMIT" "$r0" "$r1" "$s0" "$s1" "$d0" "$d1" "$t0" "$t1" <<'PY' | tee -a docs/data/incast_testbed_verification.log
import sys, datetime
n, rate, limit, r0, r1, s0, s1, d0, d1, t0, t1 = map(float, sys.argv[1:])
dt = t1 - t0
rx = (r1-r0)*8/dt/1e6; tb = (s1-s0)*8/dt/1e6; drops = d1-d0
ok = abs(rx-rate)/rate <= 0.05 and abs(rx-tb)/rate <= 0.02 and (n < 2 or drops > 0)
print(f"--- {datetime.datetime.now(datetime.UTC):%F %T}Z incast N={n:g} bottleneck {rate:g} Mbit/s queue {limit:g} pkts")
print(f"offered {n*rate:g} Mbit/s; rx_bytes {rx:.2f}  tbf_sent {tb:.2f} Mbit/s (window {dt:.2f}s, err {100*(rx-rate)/rate:+.1f}%); bottleneck drops in window: {int(drops)}  {'PASS' if ok else 'FAIL'}")
sys.exit(0 if ok else 1)
PY
echo "--- final qdisc stats at the bottleneck port:"
ip netns exec gfi_sw tc -s qdisc show dev pr
