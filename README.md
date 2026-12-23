# MoonRDS

[![CI](https://github.com/Ridge-Lab/moonrds/actions/workflows/ci.yml/badge.svg)](https://github.com/Ridge-Lab/moonrds/actions/workflows/ci.yml)
[在线试用 / Workbench](https://ridge-lab.github.io/moonrds/) · [Mooncakes](https://mooncakes.io/docs/Ridge-Lab/moonrds) · [MIT](LICENSE)

**在 MoonBit 中读写 R 的统计数据文件。** 读取 `saveRDS()` 保存的单个对象，或从 `save()` 工作区提取具名对象。选列后可直接交还给 R，保留因子水平、行名、日期、时区以及 NA 与 NaN 的区别。库运行时无需 R、Python 或外部动态库。

MoonRDS is a MoonBit library for exchanging statistical objects with R. It includes a local-file browser workbench and a CLI. The codec, indexing, statistics and transformations are written in MoonBit. Node handles files and arguments. R is an independent test oracle.

## Try it

Open the [workbench](https://ridge-lab.github.io/moonrds/), uncheck **id**, then export. Reopen the result in the browser or run `d <- readRDS(file.choose())` in R. Expect four columns, an ordered factor and distinct missing and NaN readings. Processing happens inside your browser. You can also serve the built site locally.

Install the [MoonBit toolchain](https://www.moonbitlang.com/download/). CI pins `moonc 1.0.0-rc1+3c0520448` with the matching core library. A second JS lane follows the latest SDK. RC3 (1.0.0-rc3+59b6157b9) also passed local check, build, test and demo on JS, Wasm and Wasm GC. Use Node 24 for the CLI. From a fresh checkout:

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

The MoonBit demo prints `rows=3, columns=2, selected=site` and `["north",null,"south"]`. The separate CLI example has five columns. Write commands refuse to overwrite an existing file. Use fresh output paths when repeating examples.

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
}
```

- `read` / `write` handle one RDS object. `load` / `save` handle an ordered array of named workspace objects. `decode` detects either form in one pass. `header` validates framing only.
- Use `as_frame().project([1, 0])` for positional selection, including duplicate names. Name-based selection rejects ambiguous labels. `profile()` reports missing, NaN and infinite counts, finite extrema and a short preview. List previews show child lengths.
- `as_factor()` checks one-based codes and preserves unused levels. A missing code and an NA level are distinct. `dates` stores epoch days, `timestamps` stores epoch seconds with a timezone label.
- `matrix_rows` converts row-major input, `row_major()` reverses the layout and `offset([row, col])` takes zero-based coordinates. R stores the first dimension contiguously.
- Handle `RError` at your application boundary. `BadData`, `Unsupported` and `Limit` carry uncompressed byte positions where available. `Invalid` denotes a caller or shape error.

## Reproduce with R

Start R in the repository after the JS build. Generate files locally from base R datasets:

```r
saveRDS(iris, "_build/iris.rds", version=3)
save(iris, mtcars, file="_build/data.RData", version=2)
```

```sh
node tools/moonrds.mjs select _build/iris.rds _build/petal.rds Species Sepal.Width
node tools/moonrds.mjs extract _build/data.RData _build/cars.rds mtcars
node tools/moonrds.mjs --v2 --raw rewrite _build/iris.rds _build/v2.rds
```

```r
stopifnot(identical(readRDS("_build/petal.rds"), iris[c("Species","Sepal.Width")]),
          identical(readRDS("_build/cars.rds"), mtcars),
          identical(readRDS("_build/v2.rds"), iris),
          infoRDS("_build/v2.rds")$version == 2L)
```

## Compatibility

The supported unit is a statistical data object, including its stored attributes. R itself has no universal compatibility guarantee for serialized session state. MoonRDS never evaluates R code or loads an R package.

| Area | Read and write contract |
| --- | --- |
| Envelope | XDR serialization versions 2 and 3, single-object RDS and tagged-pairlist RDX2/RDX3 workspaces. Raw and gzip. Default output is gzip v3. Input transport and physical object encodings may change. |
| Data | NULL, logical, integer, double, complex, character, raw, lists, ordered attributes, names, referenced symbols, calls with ordinary named or unnamed arguments, singleton environment markers. UTF-8, ASCII and marked Latin-1 read, ASCII/UTF-8 write. |
| Statistics | Data frames, factors, ordered factors, Date, POSIXct, matrices, arrays, dimnames and ordinary S3 attributes. Unknown classes are retained as data. No subclass methods, timezone conversion or automatic repair of class-specific metadata after projection. |
| ALTREP | Materializes base compact integer/real sequences, supported atomic wrappers and deferred integer strings with default formatting. Writes ordinary vectors. |
| Out of scope | ASCII and machine-native streams, bzip2/xz/zstd envelopes, arbitrary native code pages, long vectors, unsupported ALTREP classes or formatting, closures, user-defined environments, external pointers, S4 and executable session restoration. Re-save supported data with `saveRDS(x, "data.rds", version=2, compress="gzip")` when an R-side encoding is incompatible. |

Input defaults are 64 MiB each for compressed and decompressed bytes, 4 million vector elements, 1 million object nodes and depth 96. Pass a custom `max=@moonrds.limits()` record with selected fields changed. These are per-document checks, not a cap on process memory. Writers assume application-owned data and reject nesting beyond 96. Profiles operate on storage values. Only finite observations contribute to numeric ranges.

## How selective decoding works

Column names live in attributes **after** the list elements. A decoder cannot identify columns by name on its first pass over the values. [projection.mbt](projection.mbt) records offsets for plain integer, double, complex and raw payloads. It consumes variable-width or attributed columns immediately to preserve the global symbol table. After validating names and row counts, `index_frame` can decode only the spans requested. The complete uncompressed input remains resident. Gzip still requires full decompression and this is not file-level random access.

To compare against full decoding, run `node tests/bench.mjs` after the JS build. This projects the last of eight double columns from 50,000 rows, checks byte equality first, warms both paths twice and alternates order for 11 timed runs. On one Windows x64 run with Node 24.14.1 and RC1, medians were 39.08 ms indexed and 99.24 ms eager. The test includes re-encoding and excludes disk I/O. Timings vary with hardware and runtime. CI does not assert a speed threshold.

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

RC3 changes the generated comment on the first line of each interface file. CI checks the interface diff using RC1. The interoperability harness requires `Rscript` on PATH, with base R and datasets. [CI](.github/workflows/ci.yml) checks, builds, tests and runs the demo on JS, Wasm, Wasm GC and Linux Native. The CLI and workbench use the JS build. Windows Native is unverified. The local LLVM-MinGW headers failed to compile the RC1 SDK's Windows runtime. Use JS or Wasm on Windows. The core gzip module is experimental and explicitly acknowledged in `moon.pkg`.

- [tests/oracle.R](tests/oracle.R) creates inputs directly with R, then R reads the MoonBit outputs. Fifteen objects cross versions in both directions. Tests cover two workspaces, three projections, extraction, and a table produced independently in MoonBit.
- `datasets::Orange` exposed a formula attribute that initially failed as type 6. [language.mbt](language.mbt) now preserves the unevaluated call tree and environment marker. The original dataset stays in the oracle. `airquality` checks 37 missing ozone and 7 missing solar observations.
- [robustness_test.mbt](robustness_test.mbt) checks malformed lengths, input prefixes, 96 generated tables, mutation agreement, nested budgets and cyclic writer input. [projection_test.mbt](projection_test.mbt) includes 100,000 rows and 4,800,000 deferred bytes.

Build the local workbench with `node tools/site.mjs` after `moon build --target js`. Serve it using `python -m http.server 8080 --bind 127.0.0.1 --directory _build/site` and open [localhost](http://127.0.0.1:8080/).

## Ecosystem and provenance

[MoonDTA](https://mooncakes.io/docs/trail-it/moondta), [MoonSAV](https://mooncakes.io/docs/z2823253773-p/moonsav) and [TransferWeave](https://mooncakes.io/docs/yourenA1108/transferweave) target Stata, SPSS and SAS XPORT respectively. [MoonData](https://mooncakes.io/docs/moonbitstack/moondata) provides general data frame operations. MoonRDS supplies R's object serialization and attribute semantics. Converting to plain CSV first would require carrying a separate description of factor order, unused levels, NA types and timezones.

This is an independent MoonBit implementation informed by [R Internals § Serialization Formats](https://cran.r-project.org/doc/manuals/r-release/R-ints.html#Serialization-Formats), [R's readRDS documentation](https://stat.ethz.ch/R-manual/R-devel/library/base/html/readRDS.html) and observed output from R. [Python rdata](https://rdata.readthedocs.io/) illustrates the same cross-language use case. No R or Python implementation source is vendored. The test harness creates datasets locally. The short sequence fixture is the serialization of `1:5`. The only library dependency is MoonBit core. AI assistance was used for implementation, testing and documentation. See the [MIT license](LICENSE).
