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
package uk.ac.manchester.tornado.benchmarks.saxpy;

import static uk.ac.manchester.tornado.api.math.TornadoMath.findULPDistance;
import static uk.ac.manchester.tornado.benchmarks.LinearAlgebraArrays.saxpy;

import uk.ac.manchester.tornado.api.TaskGraph;
import uk.ac.manchester.tornado.api.TornadoExecutionPlan;
import uk.ac.manchester.tornado.api.common.TornadoDevice;
import uk.ac.manchester.tornado.api.enums.DataTransferMode;
import uk.ac.manchester.tornado.api.types.arrays.FloatArray;
import uk.ac.manchester.tornado.benchmarks.BenchmarkDriver;
import uk.ac.manchester.tornado.benchmarks.LinearAlgebraArrays;

/**
 * <p>
 * How to run?
 * </p>
 * <code>
 * tornado -m tornado.benchmarks/uk.ac.manchester.tornado.benchmarks.BenchmarkRunner saxpy
 * </code>
 */
public class SaxpyTornado extends BenchmarkDriver {

    private final int numElements;

    private FloatArray x;
    private FloatArray y;
    private final float alpha = 2f;
    // y is an input as well as the output: y = alpha * x + y.
    private static final float INITIAL_Y = 1f;

    public SaxpyTornado(int iterations, int numElements) {
        super(iterations);
        this.numElements = numElements;
    }

    @Override
    public void setUp() {
        x = new FloatArray(numElements);
        y = new FloatArray(numElements);

        for (int i = 0; i < numElements; i++) {
            x.set(i, i);
        }
        y.init(INITIAL_Y);

        taskGraph = new TaskGraph("benchmark");
        taskGraph.transferToDevice(DataTransferMode.EVERY_EXECUTION, x, y);
        taskGraph.task("saxpy", LinearAlgebraArrays::saxpy, alpha, x, y);
        taskGraph.transferToHost(DataTransferMode.EVERY_EXECUTION, y);

        immutableTaskGraph = taskGraph.snapshot();
        executionPlan = new TornadoExecutionPlan(immutableTaskGraph);
        executionPlan.withPreCompilation();
    }

    @Override
    public void tearDown() {
        executionResult.getProfilerResult().dumpProfiles();

        x = null;
        y = null;

        executionPlan.resetDevice();
        super.tearDown();
    }

    @Override
    public void runBenchmark(TornadoDevice device) {
        executionResult = executionPlan.withDevice(device).execute();
    }

    @Override
    public boolean validate(TornadoDevice device) {
        // Start from a known y, so a run that does not read the host's y gives a wrong result.
        y.init(INITIAL_Y);
        final FloatArray expected = new FloatArray(numElements);
        expected.init(INITIAL_Y);
        saxpy(alpha, x, expected);

        runBenchmark(device);
        executionPlan.clearProfiles();

        final float ulp = findULPDistance(y, expected);
        final boolean valid = ulp < MAX_ULP;
        System.out.printf("Number validation: %s\n", valid);
        return valid;
    }
}
