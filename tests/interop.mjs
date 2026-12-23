import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { exchange } from "./exchange.mjs";
import assert from "node:assert/strict";

mkdirSync("_build", {recursive: true});
const cwd = mkdtempSync(resolve("_build", "oracle-"));
const oracle = readFileSync("tests/oracle.R", "utf8");
writeFileSync(join(cwd, "driver.R"), oracle + '\nif (commandArgs(TRUE)[1]=="generate") generate() else print(verify())\n');
const r = mode => execFileSync("Rscript", ["--vanilla", "driver.R", mode], {cwd, stdio: "inherit"});
r("generate");
await exchange(readdirSync(cwd), n => new Uint8Array(readFileSync(join(cwd,n))),
  (n,b) => writeFileSync(join(cwd,n),b));
r("verify");
const cli = (...args) => execFileSync(process.execPath, [resolve("tools/moonrds.mjs"), ...args], {cwd, stdio:"pipe"});
assert.equal(JSON.parse(cli("inspect","iris3.rds")).rows, 150);
cli("select","iris3.rds","cli.rds","Species","Sepal.Width");
assert.deepEqual(readFileSync(join(cwd,"cli.rds")),readFileSync(join(cwd,"projection.rds")));
assert.throws(() => cli("rewrite","iris3.rds","cli.rds"));
assert.throws(() => cli("select","iris3.rds","bad.rds","missing"));
console.log("CLI projection, non-overwrite and error status OK");
