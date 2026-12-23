import assert from "node:assert/strict";
import { process_r, example } from "../_build/js/debug/build/bridge/bridge.js";

export async function exchange(files, read, write) {
  function transform(name, input, op, args = "", version = 3) {
    const result = process_r(input, op, args, version, version === 3);
    if (result[0]) throw new Error(name + ": " + new TextDecoder().decode(result.subarray(1)));
    return result.slice(1);
  }
  for (const name of files.filter(f => /[23]\.rd[sa]$/.test(f))) {
    const source = await read(name);
    const version = name.endsWith("2.rds") || name.endsWith("2.rda") ? 3 : 2;
    const out = transform(name, source, "rewrite", "", version);
    await write("out-" + name, out);
    console.log(name, source.length, "->", out.length);
  }
  const input = await read("iris3.rds");
  const info = JSON.parse(new TextDecoder().decode(transform("iris", input, "inspect")));
  assert.equal(info.rows, 150);
  const aq = JSON.parse(new TextDecoder().decode(transform("airquality", await read("airquality3.rds"), "inspect")));
  assert.equal(aq.columns[0].profile.na, 37);
  assert.equal(aq.columns[1].profile.na, 7);
  assert.deepEqual(info.columns[4].profile.samples, Array(4).fill("setosa"));
  assert.equal(info.columns.length, 5);
  assert.deepEqual(info.columns[4].value.class, ["factor"]);
  await write("projection.rds", transform("iris", input, "select", '["Species","Sepal.Width"]'));
  await write("row-id.rds", transform("mtcars", await read("mtcars2.rds"), "select", '["mpg","hp"]'));
  await write("time.rds", transform("times", await read("times3.rds"), "select", '["ts","cat"]'));
  await write("extracted.rds", transform("bundle", await read("bundle3.rda"), "extract", "b"));
  await write("made.rds", example());
  assert.equal(process_r(await read("unsupported.rds"), "rewrite", "", 3, true)[0], 1);
}
