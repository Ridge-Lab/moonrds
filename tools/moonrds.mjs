#!/usr/bin/env node
import { readFileSync, writeFileSync, statSync } from "node:fs";
import { process_r, example } from "../_build/js/debug/build/bridge/bridge.js";

const usage = `moonrds [--v2] [--raw] COMMAND ...
  inspect INPUT
  rewrite INPUT OUTPUT
  select INPUT OUTPUT COLUMN [COLUMN...]
  extract INPUT OUTPUT NAME
  example OUTPUT
Writes new files only. Default output: gzip XDR v3.`;
function run(argv) {
  let version = 3, gzip = true;
  while (argv[0]?.startsWith("--")) {
    const flag = argv.shift();
    if (flag === "--v2") version = 2;
    else if (flag === "--raw") gzip = false;
    else if (flag === "--help") return console.log(usage);
    else throw new Error(usage);
  }
  const [op, input, output, ...names] = argv;
  if (op === "example" && argv.length === 2 && version === 3 && gzip) {
    const bytes = example();
    if (!bytes.length) throw new Error("could not create example");
    return writeFileSync(input, bytes, { flag: "wx" });
  }
  if (!(op === "inspect" && argv.length === 2 ||
        op === "rewrite" && argv.length === 3 ||
        op === "select" && names.length > 0 ||
        op === "extract" && names.length === 1)) throw new Error(usage);
  const st = statSync(input);
  if (!st.isFile() || st.size > 67108864) throw new Error("expected a file up to 64 MiB");
  const args = op === "extract" ? names[0] : JSON.stringify(names);
  const bytes = process_r(new Uint8Array(readFileSync(input)), op, args, version, gzip);
  const result = bytes.subarray(1);
  if (bytes[0]) throw new Error(new TextDecoder().decode(result));
  if (op === "inspect") {
    console.log(JSON.stringify(JSON.parse(new TextDecoder().decode(result)), null, 2));
  } else {
    writeFileSync(output, result, { flag: "wx" });
  }
}
try { run(process.argv.slice(2)); }
catch (err) { console.error(err.message); process.exitCode = 1; }
