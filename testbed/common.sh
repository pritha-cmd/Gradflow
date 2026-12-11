#!/usr/bin/env bash
# Shared helpers for testbed scripts. Source this, don't run it.
# Requires root (netns, tc, sysctl).
if [[ $EUID -ne 0 ]]; then echo "run with sudo"; exit 1; fi

NS_SND=gf_snd
NS_RCV=gf_rcv
IP_SND=10.10.0.1
IP_RCV=10.10.0.2

# WSL resets these on restart, so (re)apply them on every setup.
modprobe tcp_dctcp 2>/dev/null || echo "warn: tcp_dctcp unavailable"
sysctl -qw kernel.perf_event_paranoid=1
sysctl -qw kernel.kptr_restrict=0
