// Reproduce the same output through the full decoder and deferred projection.
import { performance } from "node:perf_hooks";
import assert from "node:assert/strict";
import { benchmark_data, process_r } from "../_build/js/debug/build/bridge/bridge.js";
const input = benchmark_data();
const columns = '["c7"]';
const run = op => {
  const result = process_r(input, op, columns, 3, false);
  assert.equal(result[0], 0);
  return result;
};
assert.deepEqual(run("select"), run("eager"));
const samples = {select: [], eager: []};
for (let i = 0; i < 13; ++i) {
  for (const op of i % 2 ? ["select", "eager"] : ["eager", "select"]) {
    const start = performance.now();
    run(op);
    if (i >= 2) samples[op].push(performance.now() - start);
  }
}
console.log(process.version, process.platform, process.arch, input.length, "input bytes");
for (const [op, values] of Object.entries(samples)) {
  values.sort((a,b) => a-b);
  console.log(op, "median ms", values[5].toFixed(2), "n =", values.length);
}
