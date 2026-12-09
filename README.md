# TornadoVM Benchmark Suite

Benchmarks for [TornadoVM](https://github.com/beehive-lab/TornadoVM). Each benchmark runs a sequential Java
version and a TornadoVM version of the same kernel on every accelerator TornadoVM finds, and reports the time
of each plus the speedup of TornadoVM over Java.

This suite used to live in the TornadoVM repository as the `tornado-benchmarks` module. It is now a standalone
project that builds against a TornadoVM release from Maven Central and runs on a TornadoVM SDK installed with
[SDKMAN!](https://sdkman.io/sdks/tornadovm/).

## Benchmarks

| Benchmark | Kernel | Dimensions |
|---|---|---|
| `saxpy` | `y = a * x + y` | 1D |
| `addImage` | element-wise addition of two images | 2D |
| `stencil` | 1D stencil | 1D |
| `convolvearray` | 2D convolution on an array | 2D |
| `convolveimage` | 2D convolution on an image | 2D |
| `blackscholes` | Black-Scholes option pricing | 1D |
| `montecarlo` | Monte Carlo estimation of PI | 1D |
| `blurFilter` | blur filter on an RGB image | 2D |
| `renderTrack` | render the tracking result into an image | 2D |
| `euler` | search for a^5 + b^5 + c^5 + d^5 = e^5 (Euler's sum of powers conjecture) | 2D |
| `nbody` | N-Body simulation | 1D |
| `sgemm` | single-precision matrix multiplication | 2D |
| `dgemm` | double-precision matrix multiplication | 2D |
| `mandelbrot` | Mandelbrot set | 2D |
| `dft` | discrete Fourier transform | 1D |
| `juliaset` | Julia set | 2D |

`BenchmarkRunner` also has `sgemv`, `spmv`, `dotvector`, `dotimage`, `rotatevector`, `rotateimage` and `hilbert`,
which you can run by name with the runner directly (see [Run one benchmark by hand](#run-one-benchmark-by-hand)).

## 1. Install Java 21 and TornadoVM with SDKMAN!

Install [SDKMAN!](https://sdkman.io/install) if you do not have it:

```bash
curl -s "https://get.sdkman.io" | bash
source "$HOME/.sdkman/bin/sdkman-init.sh"
```

Install a JDK 21 (any distribution; pick a `21.x` identifier from `sdk list java`, e.g. a Temurin `-tem` build):

```bash
sdk list java
sdk install java <21.x identifier>
```

Install the latest TornadoVM release, **8.2.0**, built for JDK 21, with the backend for your hardware:

| Your hardware | Command |
|---|---|
| Apple Silicon (M1-M4) | `sdk install tornadovm 8.2.0-jdk21-metal` |
| NVIDIA GPU (Linux) | `sdk install tornadovm 8.2.0-jdk21-cuda` |
| Any OpenCL device: NVIDIA / AMD / Intel GPUs, multi-core CPUs (Linux, macOS) | `sdk install tornadovm 8.2.0-jdk21-opencl` |
| Everything above (Linux) | `sdk install tornadovm 8.2.0-jdk21-full` |

SDKMAN! sets `TORNADOVM_HOME` and puts the `tornado` launcher on your `PATH`. Check that TornadoVM sees your
accelerator:

```bash
echo $TORNADOVM_HOME
tornado --devices
```

If your `JAVA_HOME` is a JDK 22 or newer, install the `8.2.0-jdk22plus-<backend>` build instead. The build in the
next step picks the matching TornadoVM API (`8.2.0-jdk21` or `8.2.0-jdk22plus`) from the JDK that runs Maven.

## 2. Build the suite

You need Maven 3.9+.

```bash
git clone https://github.com/beehive-lab/tornadovm-benchmark-suite.git
cd tornadovm-benchmark-suite
mvn package
```

This produces:

- `target/tornadovm-benchmark-suite.jar`: the benchmarks (Java module `tornado.benchmark.suite`)
- `target/lib/`: the run-time dependencies the TornadoVM SDK does not ship
- `target/jmhbenchmarks.jar`: the same benchmarks as a [JMH](https://github.com/openjdk/jmh) runner

The TornadoVM API comes from the SDK at run time; the version in `pom.xml` (`tornadovm.base.version`) and the JDK
running Maven must match the SDK you installed.

## 3. Run

All runs go through `bin/tornado-benchmarks.py`, which calls the SDK's `tornado` launcher.

**Quick check, one benchmark, with result validation:**

```bash
python3 bin/tornado-benchmarks.py --benchmark sgemm --validate --jvm="-Xms4G -Xmx4G"
```

**All benchmarks at their default size:**

```bash
python3 bin/tornado-benchmarks.py --jvm="-Xms4G -Xmx4G"
```

This takes 30-60 minutes. The script starts every JVM with `-Xms24G -Xmx24G`; on a machine with less memory than
that, pass a smaller heap with `--jvm` as above (the last `-Xms`/`-Xmx` wins).

**Other modes:**

| Command | What it does |
|---|---|
| `python3 bin/tornado-benchmarks.py --printBenchmarks` | list the benchmarks |
| `python3 bin/tornado-benchmarks.py --properties` | list the sizes and dimensions used by `--full` |
| `python3 bin/tornado-benchmarks.py --medium` | small and medium sizes for each benchmark |
| `python3 bin/tornado-benchmarks.py --full` | all sizes, up to large data sizes (long) |
| `python3 bin/tornado-benchmarks.py --jmh` | run the JMH runner (`target/jmhbenchmarks.jar`) |
| `python3 bin/runBenchmarks.py` | run all benchmarks end to end and save the logs in `benchmarks_results/` |

**Options:**

| Option | Meaning |
|---|---|
| `--benchmark <name>` | run only this benchmark |
| `--validate` | check the TornadoVM result against the Java result |
| `--iterations <n>` | iterations per size (with `--medium` / `--full`) |
| `--skipSerial` | do not run the Java version |
| `--skipTornadoVM` | do not run the TornadoVM version |
| `--skipDevices 0,1` | skip these TornadoVM devices |
| `--jvm="<flags>"` | extra JVM / TornadoVM flags, e.g. `--jvm="-Ds0.t0.device=0:1"` |
| `--profiler <silent\|console>` | enable the TornadoVM profiler |
| `--delayInterval <s>` | seconds to wait between runs |

### Run one benchmark by hand

The script prints every command it runs. The plain form is:

```bash
tornado --module-path target/tornadovm-benchmark-suite.jar:target/lib \
        --jvm="-Xms4G -Xmx4G -Dtornado.recover.bailout=False" \
        -m tornado.benchmark.suite/uk.ac.manchester.tornado.benchmarks.BenchmarkRunner \
        --params="spmv"
```

`--params` takes the benchmark name, optionally followed by the number of iterations and the size, e.g.
`--params="sgemm 20 1024 1024"`.

JMH options go the same way, e.g. one quick fork of the SAXPY JMH benchmark:

```bash
tornado --module-path target/tornadovm-benchmark-suite.jar:target/lib --jvm="-Xmx4G" \
        -jar target/jmhbenchmarks.jar --params="JMHSaxpy -f 1 -wi 1 -i 1"
```

## What to expect

Each benchmark prints one line for Java and one per TornadoVM device:

```
Performance: bm=sgemm-20-512-512, id=java-reference, average(ns)=1.091877e+08, median(ns)=1.055532e+08, firstIteration(ns)=1.458769e+08, best(ns)=1.021011e+08
Performance: bm=sgemm-20-512-512, device=0:0, average(ns)=2.596025e+06, median(ns)=1.605209e+06, firstIteration(ns)=1.960350e+07, best(ns)=1.243667e+06
, speedupAvg=..., speedupMedian=..., speedupFirstIteration=..., CV=..., deviceName= [Apple Metal] -- Apple M3 Pro
```

- `bm=<name>-<iterations>-<size>`: what was run
- `average`, `median`, `best`: time per iteration in nanoseconds; `firstIteration` includes the JIT compilation of
  the kernel, so it is always the slowest
- `speedup*`: Java time / TornadoVM time (above 1 means TornadoVM is faster)
- `CV`: coefficient of variation of the TornadoVM times, in percent; a high CV means a noisy measurement
- with `--validate`: `Number validation: true` when the TornadoVM result matches Java

Speedups depend on the kernel and the size. Compute-heavy kernels get large speedups; memory-bound kernels with
little work per element, at small sizes, can be slower than Java, because copying the data to the device costs
more than the computation. For example, with TornadoVM 7.2.0 (`7.2.0-jdk21-metal`) on an Apple M3 Pro, default
sizes (median speedup over Java):

| Benchmark | Speedup |
|---|---|
| `nbody` (16384 bodies) | ~350x |
| `sgemm` (512 x 512) | ~90x |
| `saxpy` | ~0.75x |
| `blackscholes` | ~0.85x |

Use `--medium` or `--full` to see how the speedup grows with the data size.

## Smoke test

`bin/smoke-test.sh` runs every benchmark once at a small size, with validation, and fails if one of them throws,
does not run on a TornadoVM device or validates false (a double-precision benchmark on a device without FP64 is
reported as skipped). It writes the logs and a summary table to `benchmarks_results/smoke/`.

```bash
bin/smoke-test.sh                       # all benchmarks
bin/smoke-test.sh sgemm nbody           # only these
SMOKE_SIZES=history bin/smoke-test.sh   # the sizes the performance history is measured at
```

## New TornadoVM releases

When TornadoVM publishes a release, its release pipeline dispatches a `tornadovm-release` event to this repository.
[`bump-tornadovm-version.yml`](.github/workflows/bump-tornadovm-version.yml) then sets the new version with
`bin/set-tornadovm-version.sh`, builds the suite against it on JDK 21 and JDK 25, runs `bin/smoke-test.sh` on the
release's OpenCL SDKs over PoCL (OpenCL on the CI runner's CPU) and on its `full` SDKs on a self-hosted NVIDIA GPU
runner (CUDA/PTX and OpenCL), and opens a pull request with the results. To run it by hand, dispatch the workflow
from the Actions tab with a version; uncheck `gpu` to skip the GPU runner.

## Performance across TornadoVM releases

[The performance history](https://beehive-lab.github.io/tornadovm-benchmark-suite/) shows how each benchmark's time
changes from one TornadoVM release to the next, on the self-hosted GPU runner, with TornadoVM's JDK 21 and JDK 22+
builds: through the CUDA (PTX) and the OpenCL backends on its NVIDIA GPU (the `-full` SDKs up to 8.1.0, then the
`-cuda` and `-opencl` SDKs, as 8.2.0 has no `-full`), and, from 8.2.0, the first release with HIP SDKs, through the
HIP backend on its AMD integrated GPU. It draws
[`docs/perf-history.jsonl`](docs/perf-history.jsonl): one row per release, SDK, benchmark and device, with the
median, average, best and first-iteration times, the Java time and the speedup.

For each new release, the GPU job of `bump-tornadovm-version.yml` also runs every benchmark at a larger size
(`SMOKE_SIZES=history bin/smoke-test.sh`: the default sizes, with fewer iterations where Java is slow), and the release's pull request adds the times to the history. To measure
older releases, or to measure some again, dispatch
[`perf-history-backfill.yml`](.github/workflows/perf-history-backfill.yml) with their versions: it opens a pull
request that adds them, replacing earlier rows of the same release. Both use
[`bin/perf-history.py`](bin/perf-history.py), which you can also run on your own results:

```bash
tornado --devices > devices.txt
SMOKE_SIZES=history SMOKE_LOG_DIR=benchmarks_results/history bin/smoke-test.sh
bin/perf-history.py record --log-dir benchmarks_results/history --devices devices.txt \
    --version 8.2.0 --sdk 8.2.0-jdk22plus-metal --jdk 25 --runner "my-mac" > rows.jsonl
bin/perf-history.py merge docs/perf-history.jsonl rows.jsonl
```

## License

Apache License 2.0, see [LICENSE](LICENSE).
