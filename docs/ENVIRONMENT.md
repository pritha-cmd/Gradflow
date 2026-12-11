# Environment and measurement limitations

## Host
- Windows laptop, WSL2 Ubuntu 24.04, kernel 6.18.58.1-microsoft-standard-WSL2
- 18 logical CPUs, 7.6 GiB RAM, 2 GiB swap, no GPU
- g++ 13.3.0, cmake 3.28.3, Python 3.12.3
- Project lives on the WSL ext4 filesystem (~/gradflow), not /mnt/c

## Kernel TCP baselines
- Available: reno, cubic, dctcp (after `modprobe tcp_dctcp`, done in the testbed setup script)
- BBR: not available
- net.ipv4.tcp_ecn set to 1 inside namespaces for DCTCP runs (default is 2)

## Profiling
- Hardware PMU counters (cycles, instructions): NOT supported in this VM (confirmed with `perf stat`).
- perf 6.8 (linux-tools-generic) runs against kernel 6.18; software event `cpu-clock` sampling
  needs `kernel.perf_event_paranoid=1` (resets on WSL restart). TODO confirm report works.
- Cross-checks: valgrind/callgrind, gprof, strace -c

## Timer jitter
Exact tables: `docs/data/timer_jitter.md` (regenerate with `bench/run_timer_jitter.sh`).
Error = actual wake-up time minus requested delay.

Observations (first run, rounded):
- Even on an idle, pinned core, sleeps overshoot: median ~0.1 ms for a 100 us request,
  ~0.35-0.5 ms for 1 ms, ~0.23 ms for 10 ms. p99 reaches ~0.6-0.8 ms. Rare max values of 1-13 ms.
- clock_nanosleep and epoll_pwait2 behave the same within run-to-run noise. Differences in a
  single p99 (n=1000, so p99 is the 10th-worst sample) are not evidence for either mechanism.
- Counter-intuitively, the median error was LOWER with busy loops on other cores (~30-80 us)
  than when idle. Untested hypothesis: waking an idle vCPU through the hypervisor is slow.
  Loaded runs also showed occasional multi-ms stalls (host preemption).

Implications for the design (decisions to confirm once the transport exists):
- Timer accuracy floor is ~0.5 ms typical, ~1 ms in the tail. A min-RTO sweep below ~1 ms is
  not trustworthy on this host; such points are reported as not measured, not as results.
- Pacing must not rely on one timer per packet. Use a token bucket checked at each event-loop
  wake-up and send in small bursts.
- The testbed verification script must check the measured RTT against the target, because
  tc/netem timers share this jitter.
- Option to evaluate later: busy-polling the event loop (epoll timeout 0) removes wake-up
  latency but costs one core per endpoint, which matters with N=16 senders on 18 logical CPUs.

## Known limitations
- Single virtualized host: all "network" is veth/bridge/tc in one kernel sharing CPU with the
  endpoints. Only RELATIVE comparisons between protocols are reported.
- Timer jitter and CPU contention add noise to RTT and RTO behavior; headline incast runs use
  N <= 16 with senders pinned to distinct cores.
- Hardware counters unavailable in the VM.

### Unexplained transient (documented, not resolved)
Three consecutive runs (23:01-23:02Z, log: testbed_verification_v3_unexplained_udp_78pct.log)
measured ~78% UDP rate. Manual replays, with rx_bytes and tbf's own counter, gave 99.7-99.9%,
and the script re-run 3 times afterwards gave 99.4-99.9%. Cause not identified (no CPU load,
no stray processes seen). The script now records both counters and the window length on every
run and flags disagreement, so any recurrence will be diagnosable.

## Incast testbed verification (testbed/verify_incast.sh; log: docs/data/incast_testbed_verification.log)
N UDP floods, each offering the bottleneck rate (total offered = N x rate), 100 Mbit/s bottleneck,
50-packet drop-tail queue on the switch port toward the receiver. Receiver rx_bytes and tbf's own
Sent counter agree and equal the target within 0.1% for N=4 and N=16; drops occur at the
bottleneck queue (tc 'dropped'). Note: at N=16 iperf3 printed one control-stream error during
setup (cause not investigated; the measurement window was unaffected). Only relative comparisons
between protocols will be reported.
