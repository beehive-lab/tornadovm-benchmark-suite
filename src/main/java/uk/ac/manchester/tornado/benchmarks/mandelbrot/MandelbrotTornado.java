/*
 * Copyright (c) 2013-2023, APT Group, Department of Computer Science,
 * The University of Manchester.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 *
 */
package uk.ac.manchester.tornado.benchmarks.mandelbrot;

import uk.ac.manchester.tornado.api.TaskGraph;
import uk.ac.manchester.tornado.api.TornadoExecutionPlan;
import uk.ac.manchester.tornado.api.common.TornadoDevice;
import uk.ac.manchester.tornado.api.enums.DataTransferMode;
import uk.ac.manchester.tornado.api.types.arrays.ShortArray;
import uk.ac.manchester.tornado.benchmarks.BenchmarkDriver;
import uk.ac.manchester.tornado.benchmarks.ComputeKernels;

/**
 * <p>
 * How to run?
 * </p>
 * <code>
 * tornado -m tornado.benchmarks/uk.ac.manchester.tornado.benchmarks.BenchmarkRunner mandelbrot
 * </code>
 */
public class MandelbrotTornado extends BenchmarkDriver {
    private static final double MAX_MISMATCH_RATIO = 0.01;

    int size;
    ShortArray output;

    public MandelbrotTornado(int iterations, int size) {
        super(iterations);
        this.size = size;
    }

    @Override
    public void setUp() {
        output = new ShortArray(size * size);
        taskGraph = new TaskGraph("benchmark") //
                .task("t0", ComputeKernels::mandelbrot, size, output) //
                .transferToHost(DataTransferMode.EVERY_EXECUTION, output);
        immutableTaskGraph = taskGraph.snapshot();
        executionPlan = new TornadoExecutionPlan(immutableTaskGraph);
        executionPlan.withPreCompilation();
    }

    @Override
    public void tearDown() {
        executionResult.getProfilerResult().dumpProfiles();
        output = null;
        executionPlan.resetDevice();
        super.tearDown();
    }

    @Override
    public boolean validate(TornadoDevice device) {
        ShortArray result = new ShortArray(size * size);

        executionPlan.withDevice(device).execute();
        executionPlan.clearProfiles();

        ComputeKernels.mandelbrot(size, result);

        // A pixel near the edge of the set takes up to 10000 chaotic iterations to escape, so a
        // single rounding difference between the device and the JVM (e.g. a fused multiply-add)
        // can change its value completely. Allow a small fraction of the pixels to differ.
        int mismatches = 0;
        for (int i = 0; i < size * size; i++) {
            if (output.get(i) != result.get(i)) {
                mismatches++;
            }
        }
        boolean val = mismatches <= MAX_MISMATCH_RATIO * size * size;
        if (mismatches > 0) {
            System.out.printf("Mandelbrot: %d of %d pixels differ from the Java result%n", mismatches, size * size);
        }
        System.out.printf("Number validation: " + val + "\n");
        return val;
    }

    @Override
    public void runBenchmark(TornadoDevice device) {
        executionResult = executionPlan.withDevice(device).execute();
    }
}
