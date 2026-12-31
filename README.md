# MoonRDS

[![CI](https://github.com/Ridge-Lab/moonrds/actions/workflows/ci.yml/badge.svg)](https://github.com/Ridge-Lab/moonrds/actions/workflows/ci.yml)
[在线试用 / Workbench](https://ridge-lab.github.io/moonrds/) · [Mooncakes](https://mooncakes.io/docs/Ridge-Lab/moonrds) · [MIT](LICENSE)

**在 MoonBit 中完整读写 R 的 XDR v2/v3 序列化文件（RDS / RData）。** 支持读取 `saveRDS()` 保存的单个对象，或从 `save()` 工作区提取具名对象；涵盖数据框、因子、日期/时区、矩阵与数组、**S4 对象（纯 `S4SXP` 与扩展基础类型的 S4 类）**、闭包与字节码（`BCODESXP`）、用户环境与共享引用（`REFSXP`）、表达式与配对列表、原语、外部指针、弱引用与 ALTREP。选列或改写后可直接交还给 R，保留因子水平、行名、S4 标记与槽位以及 NA 与 NaN 的区别。库运行时无需 R、Python 或外部动态库。

MoonRDS is a pure MoonBit R XDR v2/v3 serialization library for exchanging statistical objects with R, including first-class S4 objects, data frames, factors, matrices, closures, bytecode, environments and ALTREP descriptors. It includes a local-file browser workbench and a CLI. The codec, indexing, statistics and transformations are written in MoonBit. Node handles files and arguments. R is an independent test oracle.

## Try it

Open the [workbench](https://ridge-lab.github.io/moonrds/), uncheck **id**, then export. Reopen the result in the browser or run `d <- readRDS(file.choose())` in R. Expect four columns, an ordered factor and distinct missing and NaN readings. Processing happens inside your browser. You can also serve the built site locally.

Install the [MoonBit toolchain](https://www.moonbitlang.com/download/) (`moonc >= 1.0.0-rc3`). CI tracks the latest MoonBit SDK (`>= 1.0.0-rc3`) across JS, Wasm, Wasm GC and Linux Native in both debug and release modes. Use Node 24 for the CLI. From a fresh checkout:

```sh
git clone https://github.com/Ridge-Lab/moonrds
cd moonrds
moon version --all
moon run cmd/demo --target wasm-gc
moon build --target js --deny-warn
node tools/moonrds.mjs example _build/demo.rds
node tools/moonrds.mjs inspect _build/demo.rds
node tools/moonrds.mjs select _build/demo.rds _build/small.rds site reading
```

The MoonBit demo prints `rows=3, columns=2, selected=site`, `["north",null,"south"]`, and `s4=Sensor, slots=2, is_s4=true`. The separate CLI example has five columns. Write commands refuse to overwrite an existing file. Use fresh output paths when repeating examples.

## Use the library

In your MoonBit project run `moon add Ridge-Lab/moonrds` and add `import { "Ridge-Lab/moonrds" }` to the consuming `moon.pkg`.

```moonbit
fn main {
  let group = @moonrds.factor([Some(2), None, Some(1)], [
    Some("control"), Some("test"),
  ], ordered=true)
  let table = @moonrds.data_frame([
    ("group", group),
    ("n", @moonrds.value(Integers([Some(10), None, Some(0)]))),
  ])
  let bytes = @moonrds.write(table)
  let indexed = @moonrds.index_frame(bytes)
  let selected = indexed.select(["group"]).as_frame()
  println(selected.rows)

  // First-class S4 construction, round-trip and slot access
  let sensor = @moonrds.s4_object(
    "Sensor",
    [
      ("id", @moonrds.value(Integers([Some(1), None]))),
      ("unit", @moonrds.value(Strings([Some("hPa")]))),
    ],
    package_name=Some(".GlobalEnv"),
  )
  let decoded = @moonrds.read(@moonrds.write(sensor)).as_s4()
  println("\{decoded.class_name} slots=\{decoded.slots.length()}")
}
```

- `read` / `write` handle one RDS object. `load` / `save` handle an ordered array of named workspace objects. `decode` detects either form in one pass. `header` validates framing only.
- `s4_object` builds pure `S4SXP` (wire type 25) instances; `s4_value` builds S4 instances extending base R storage types (`numeric`, `integer`, `list`, `matrix`, `environment`, etc.) with `S4_OBJECT_MASK` (`0x10`) preserved in `Value.levels`. Use `is_s4()`, `s4_class()`, `slot(name)`, `s4_slots()`, and `as_s4()` to inspect and validate S4 objects.
- Use `as_frame().project([1, 0])` for positional selection, including duplicate names. Name-based selection rejects ambiguous labels. `profile()` reports missing, NaN and infinite counts, finite extrema and a short preview. List previews show child lengths; S4 previews show `@slot` names.
- `as_factor()` checks one-based codes and preserves unused levels. A missing code and an NA level are distinct. `dates` stores epoch days, `timestamps` stores epoch seconds with a timezone label.
- `matrix_rows` converts row-major input, `row_major()` reverses the layout and `offset([row, col])` takes zero-based coordinates. R stores the first dimension contiguously.
- Handle `RError` at your application boundary. `BadData`, `Unsupported` and `Limit` carry uncompressed byte positions where available. `Invalid` denotes a caller or shape error.

## Reproduce with R

Start R in the repository after the JS build. Generate files locally from base R datasets and S4 classes:

```r
library(methods)
setClass("Sensor", slots = c(id = "integer", unit = "character"))
sensor <- new("Sensor", id = c(1L, NA_integer_), unit = "hPa")
saveRDS(iris, "_build/iris.rds", version = 3)
saveRDS(sensor, "_build/sensor.rds", version = 3)
save(iris, mtcars, sensor, file = "_build/data.RData", version = 2)
```

```sh
node tools/moonrds.mjs select _build/iris.rds _build/petal.rds Species Sepal.Width
node tools/moonrds.mjs --v2 rewrite _build/sensor.rds _build/sensor_v2.rds
node tools/moonrds.mjs extract _build/data.RData _build/cars.rds mtcars
node tools/moonrds.mjs --v2 --raw rewrite _build/iris.rds _build/v2.rds
```

```r
stopifnot(identical(readRDS("_build/petal.rds"), iris[c("Species","Sepal.Width")]),
          identical(readRDS("_build/sensor_v2.rds"), sensor),
          isS4(readRDS("_build/sensor_v2.rds")),
          identical(readRDS("_build/cars.rds"), mtcars),
          identical(readRDS("_build/v2.rds"), iris),
          infoRDS("_build/v2.rds")$version == 2L)
```

## Compatibility

MoonRDS targets **complete R XDR v2/v3 binary serialization compatibility** as a pure, passive data codec. Every serialized R object graph—including S4 objects, environments, closures, bytecode and ALTREP descriptors—is preserved structurally without ever executing R code or loading external packages.

| Area | Read and write contract |
| --- | --- |
| Envelope | Complete XDR serialization versions 2 and 3, single-object RDS and tagged-pairlist RDX2/RDX3 workspaces. Raw and gzip envelopes. Default output is gzip v3. 64-bit long-vector length headers (`ReadLENGTH`) are decoded under configured `Limits.elements`. |
| Atomic & Container SEXP | `NILSXP`/`NILVALUE_SXP`, `LGLSXP`, `INTSXP`, `REALSXP` (distinguishing `NA_real_` from `NaN`), `CPLXSXP`, `STRSXP`/`CHARSXP` (UTF-8, ASCII, marked Latin-1 read; ASCII/UTF-8 write), `RAWSXP`, `VECSXP`, `EXPRSXP`, `LISTSXP`, `DOTSXP`, `LANGSXP`, `SYMSXP`, ordered attributes, `gp`/`levels` flags and full 1-based `REFSXP` sharing. |
| S4 Objects | Full first-class support for both pure `S4SXP` (`OBJSXP`, type 25) and S4 classes extending any base R type (`numeric`, `integer`, `list`, `matrix`, `environment`, `closure`, ALTREP vectors, etc.) via exact `S4_OBJECT_MASK` (`0x10`) flag preservation, class/package metadata and slot accessors (`s4_object`, `s4_value`, `as_s4`, `slot`, `is_s4`). |
| Statistical Types | Data frames, factors, ordered factors, `Date`, `POSIXct`, matrices, arrays, `dimnames`, formulas and arbitrary S3/S4 attributes. Unknown classes are retained verbatim as data. No subclass method dispatch, timezone conversion or automatic repair of class-specific metadata after projection. |
| Environments, Closures & Runtime SEXP | Singleton markers (`GLOBALENV`, `BASEENV`, `EMPTYENV`, `BASENAMESPACE`), `PACKAGESXP`, `NAMESPACESXP`, `PERSISTSXP`, user `ENVSXP` (locked flag, enclosure, frame, hash table, attributes, S4 flag and shared/cyclic `REFSXP` identity), `CLOSXP`, `PROMSXP`, `SPECIALSXP`, `BUILTINSXP`, `BCODESXP` (including `BCREPDEF`, `BCREPREF`, `ATTRLANGSXP`, `ATTRLISTSXP`), `EXTPTRSXP`, `WEAKREFSXP`, `MISSINGARG_SXP` and `UNBOUNDVALUE_SXP`—preserved passively as data. |
| ALTREP | Materializes base compact integer/real sequences, supported atomic wrappers and deferred integer strings with default formatting (preserving `S4_OBJECT_MASK` and attributes); preserves custom or non-base `ALTREP_SXP` descriptors losslessly as `Data::Altrep` for round-trip back to R. |
| Non-XDR / Runtime Boundaries | ASCII (`A\n`) and machine-native (`B\n`) streams, bzip2/xz/zstd compression wrappers, byte-encoded strings (`BYTES`), arbitrary legacy native code pages and live R code execution are intentionally outside this XDR/gzip data-codec scope. Re-save non-XDR or bzip2/xz files with `saveRDS(x, "data.rds", compress = "gzip")` when needed. |

Input defaults are 64 MiB each for compressed and decompressed bytes, 4 million vector elements, 1 million object nodes and depth 96. Pass a custom `max=@moonrds.limits()` record with selected fields changed. These are per-document checks, not a cap on process memory. Writers assume application-owned data and reject nesting beyond 96. Profiles operate on storage values. Only finite observations contribute to numeric ranges.

## How selective decoding works

Column names live in attributes **after** the list elements. A decoder cannot identify columns by name on its first pass over the values. [projection.mbt](projection.mbt) records offsets for plain integer, double, complex and raw payloads. It consumes variable-width or attributed columns immediately to preserve the global reference table. After validating names and row counts, `index_frame` can decode only the spans requested. The complete uncompressed input remains resident. Gzip still requires full decompression and this is not file-level random access.

To compare against full decoding, run `node tests/bench.mjs` after the JS build. This projects the last of eight double columns from 50,000 rows, checks byte equality first, warms both paths twice and alternates order for 11 timed runs. Timings vary with hardware and runtime; CI runs the benchmark for regression visibility without asserting a hardware-specific threshold.

## Verification

```sh
moon fmt --check
moon info
moon check --target js --deny-warn
moon build --target js --deny-warn
moon test --target js --deny-warn
node tests/interop.mjs
node tests/bench.mjs
```

CI checks formatting (`moon fmt --check`), generated `.mbti` interface snapshots (`moon info`), debug and release tests across JS, Wasm, Wasm GC and Linux Native on the latest MoonBit toolchain (`moonc >= 1.0.0-rc3`). The interoperability harness requires `Rscript` on PATH, with base R (`datasets`, `methods`, `compiler`). [CI](.github/workflows/ci.yml) checks, builds, tests and runs the demo on JS, Wasm, Wasm GC and Linux Native. The CLI and workbench use the JS build. The core gzip module is experimental and explicitly acknowledged in `moon.pkg`.

- [tests/oracle.R](tests/oracle.R) creates inputs directly with R, then R reads the MoonBit outputs. Twenty-eight object categories (56 bidirectional XDR v2 ↔ v3 round trips, including pure `S4SXP`, S4 extending `numeric`/`list`/`integer` ALTREP/`environment`, closures, `compiler::cmpfun` bytecode, shared/cyclic and locked user environments, expressions, pairlists, primitives and namespaces), two RData workspaces containing S4 objects, three projections, extraction, and independent MoonBit-built data frames and S4 objects are verified with `identical()` and `isS4()`.
- [s4_test.mbt](s4_test.mbt) and [xdr_compat_test.mbt](xdr_compat_test.mbt) verify exact XDR v2/v3 header words (`0x00010319` for `S4SXP`, `0x0001030e` for S4 `numeric`), S4 slot APIs, bytecode repetition tables (`BCREPDEF`/`BCREPREF`), cyclic environment references, external pointers, weak references, custom ALTREP preservation and 64-bit long-vector length budgets.
- [robustness_test.mbt](robustness_test.mbt) checks malformed lengths, input prefixes, 96 generated tables, mutation agreement, nested budgets and cyclic writer input. [projection_test.mbt](projection_test.mbt) includes 100,000 rows and 4,800,000 deferred bytes.

Build the local workbench with `node tools/site.mjs` after `moon build --target js`. Serve it using `python -m http.server 8080 --bind 127.0.0.1 --directory _build/site` and open [localhost](http://127.0.0.1:8080/).

## Ecosystem and provenance

[MoonDTA](https://mooncakes.io/docs/trail-it/moondta), [MoonSAV](https://mooncakes.io/docs/z2823253773-p/moonsav) and [TransferWeave](https://mooncakes.io/docs/yourenA1108/transferweave) target Stata, SPSS and SAS XPORT respectively. [MoonData](https://mooncakes.io/docs/moonbitstack/moondata) provides general data frame operations. MoonRDS supplies R's object serialization and attribute/S4 semantics. Converting to plain CSV first would require carrying a separate description of factor order, unused levels, NA types, timezones and S4 slots.

This is an independent MoonBit implementation informed by [R Internals § Serialization Formats](https://cran.r-project.org/doc/manuals/r-release/R-ints.html#Serialization-Formats), [R's readRDS documentation](https://stat.ethz.ch/R-manual/R-devel/library/base/html/readRDS.html) and observed output from R. [Python rdata](https://rdata.readthedocs.io/) illustrates the same cross-language use case. No R or Python implementation source is vendored. The test harness creates datasets locally. The short sequence fixture is the serialization of `1:5`. The only library dependency is MoonBit core. AI assistance was used for implementation, testing and documentation. See the [MIT license](LICENSE).
