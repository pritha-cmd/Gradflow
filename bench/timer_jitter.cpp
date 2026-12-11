// Phase 0: measure timer accuracy on this host.
// For each requested delay, report (actual - requested) in microseconds.
// Two mechanisms: clock_nanosleep and epoll_pwait2 (timeout with ns resolution),
// because the transport's event loop will use epoll for its timers.
#include <time.h>
#include <sys/epoll.h>
#include <unistd.h>
#include <algorithm>
#include <cstdio>
#include <vector>
#include <cstdint>

static int64_t now_ns() {
    timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return int64_t(t.tv_sec) * 1000000000LL + t.tv_nsec;
}

static void report(const char* mech, int64_t req_us, std::vector<double>& err) {
    std::sort(err.begin(), err.end());
    size_t n = err.size();
    printf("| %-14s | %8lld | %5zu | %8.1f | %8.1f | %8.1f | %9.1f |\n",
           mech, (long long)req_us, n, err.front(), err[n / 2],
           err[std::min(n - 1, size_t(n * 0.99))], err.back());
}

int main(int argc, char** argv) {
    int reps = argc > 1 ? atoi(argv[1]) : 1000;
    const int64_t delays_us[] = {100, 1000, 10000};
    int ep = epoll_create1(0);  // empty epoll set: epoll_pwait2 just acts as a timer

    printf("| mechanism      | req (us) |     n | min (us) | med (us) | p99 (us) | max (us)  |\n");
    printf("|----------------|----------|-------|----------|----------|----------|-----------|\n");
    for (int64_t d : delays_us) {
        // fewer reps for long delays so the run stays short
        int n = d >= 10000 ? reps / 4 : reps;
        std::vector<double> e1, e2;
        for (int i = 0; i < n; i++) {
            timespec req{0, long(d * 1000)};
            int64_t t0 = now_ns();
            clock_nanosleep(CLOCK_MONOTONIC, 0, &req, nullptr);
            e1.push_back((now_ns() - t0) / 1000.0 - d);
        }
        for (int i = 0; i < n; i++) {
            timespec to{0, long(d * 1000)};
            epoll_event ev;
            int64_t t0 = now_ns();
            epoll_pwait2(ep, &ev, 1, &to, nullptr);
            e2.push_back((now_ns() - t0) / 1000.0 - d);
        }
        report("clock_nanosleep", d, e1);
        report("epoll_pwait2", d, e2);
    }
    return 0;
}
