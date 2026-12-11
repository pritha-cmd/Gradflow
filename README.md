# GradFlow

A user-space reliable transport over UDP (C++17) for data-center incast,
evaluated on an emulated testbed (Linux network namespaces + tc), with
distributed-training gradient traffic as the motivating workload.

**Status: work in progress. No results yet.** Every number reported here
will be produced by a script in this repo; experiments not yet run are marked TODO.

## Layout
- `transport/`  transport library, CLI tools, unit tests
- `testbed/`    namespace/veth/tc setup and verification scripts
- `bench/`      micro-benchmarks and experiment drivers
- `analysis/`   statistics and plotting scripts
- `docs/`       DESIGN.md (decisions), ENVIRONMENT.md (host and limitations), RESULTS.md

## Build
    cmake -S . -B build && cmake --build build -j8
    ctest --test-dir build --output-on-failure
    # sanitizer build
    cmake -S . -B build-asan -DGF_SANITIZE=ON && cmake --build build-asan -j8

## Limitations
Single virtualized host (WSL2): see docs/ENVIRONMENT.md. Only relative
comparisons between protocols are reported.
