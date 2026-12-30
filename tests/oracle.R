# Run with Rscript via tests/interop.mjs, or source inside WebR.
# No third-party R packages or redistributed fixtures.
suppressPackageStartupMessages(library(methods))

setClass("SampleS4", slots = c(
  id = "integer",
  label = "character",
  flag = "logical",
  when = "Date",
  cat = "factor"
))
setClass("MeasuredS4", contains = "numeric", slots = c(
  unit = "character",
  scale = "numeric"
))
setClass("BundleS4", contains = "list", slots = c(
  title = "character",
  child = "SampleS4"
))
setClass("SeqS4", contains = "integer", slots = c(
  tag = "character"
))
setClass("EnvS4", contains = "environment", slots = c(
  name = "character"
))
setClass("MoonSample", slots = c(
  id = "integer",
  label = "character"
))
setClass("MoonMeasured", contains = "numeric", slots = c(
  unit = "character"
))

make_s4_pure <- function() {
  new("SampleS4",
    id = c(1L, NA_integer_, 3L),
    label = c("a", "月亮"),
    flag = c(TRUE, NA),
    when = as.Date(c("2025-01-01", NA)),
    cat = ordered(c("low", "high"), levels = c("low", "high", "unused"))
  )
}

objects <- list(
  iris = datasets::iris,
  mtcars = datasets::mtcars,
  airquality = datasets::airquality,
  Titanic = datasets::Titanic,
  AirPassengers = datasets::AirPassengers,
  state = datasets::state.x77,
  trees = datasets::Orange,
  atomics = list(NULL, logical(), integer(), numeric(), character(), list(),
    c(TRUE, FALSE, NA), c(-1L, NA_integer_, 2147483647L), as.raw(0:255),
    c(NA_real_, NaN, -Inf, Inf, -0, pi, .Machine$double.xmin),
    c(NA_complex_, 1+2i, complex(real=NA_real_, imaginary=5)),
    c("月亮", "naïve", "", NA_character_, "NA", "🌍")),
  times = data.frame(d = as.Date(c("1969-12-31", NA, "2000-01-02")),
    ts = as.POSIXct(c(0.125, NA, -1), origin="1970-01-01", tz="UTC"),
    cat = ordered(c("b", NA, "a"), levels=c("b","a","unused"))),
  sequences = list(1:5000, as.numeric(12:1), as.character(1:5),
    sort(c(4, 2, 1)), sort(c(4L, 2L, 1L))),
  names = structure(list(a=1:3, a=3:1), class="data.frame",
    row.names=c("a", "b", "c")),
  empty = data.frame(row.names = c("one","two")),
  nested = list(scores = matrix(1:12,3,4), counts = array(1:24,c(4,2,3)),
    inner = list(tags = factor(c("a", "b", NA), exclude=NULL))),
  extras = structure(c(one=1, two=2), label="weight", units="kg", custom=list(1,2)),
  matrix_column = data.frame(id=1:3, values=I(matrix(1:6,3,2))),
  s4_pure = make_s4_pure(),
  s4_numeric = new("MeasuredS4", c(1.5, NA_real_, NaN, 4.25), unit = "m/s", scale = 1.0),
  s4_bundle = new("BundleS4",
    list(a = 1:3, df = datasets::iris[1:3, ]),
    title = "nested",
    child = make_s4_pure()
  ),
  s4_seq = new("SeqS4", 1:10, tag = "compact"),
  expr_vec = expression(x + 1, mean(y, na.rm = TRUE)),
  plist = pairlist(a = 1L, b = "two", c = NA_real_),
  primitives = list(special = base::`if`, builtin = base::sum),
  closure_plain = local({
    f <- function(x, y = 2) x * y + 1
    environment(f) <- baseenv()
    f
  }),
  closure_bc = local({
    f <- compiler::cmpfun(function(x, y = 2) {
      z <- x + y
      z * 2
    })
    environment(f) <- baseenv()
    f
  }),
  ns_ref = asNamespace("stats")
)

generate <- function() {
  for (version in 2:3) for (key in names(objects)) {
    saveRDS(objects[[key]], paste0(key, version, ".rds"), version=version,
            compress = version == 3)
  }
  for (version in 2:3) {
    e_shared <- new.env(parent = emptyenv())
    e_shared$x <- 1:5
    e_shared$label <- "shared"
    e_shared$self <- e_shared
    saveRDS(list(first = e_shared, second = e_shared),
            paste0("env_shared", version, ".rds"),
            version = version, compress = version == 3)

    e_locked <- new.env(parent = emptyenv())
    e_locked$k <- 42L
    lockEnvironment(e_locked)
    saveRDS(e_locked, paste0("env_locked", version, ".rds"),
            version = version, compress = version == 3)

    e_s4_inner <- new.env(parent = emptyenv())
    e_s4_inner$v <- 99
    s4_env <- new("EnvS4", e_s4_inner, name = "env-s4")
    saveRDS(s4_env, paste0("s4_env", version, ".rds"),
            version = version, compress = version == 3)
  }
  a <- objects$iris
  b <- objects$mtcars
  c <- objects$times
  d <- objects$s4_pure
  for (version in 2:3) save(a,b,c,d,file=paste0("bundle",version,".rda"),
                           version=version, compress=version==3)
  saveRDS(1:3, "unsupported.rds", ascii = TRUE)
}

verify <- function() {
  for (version in 2:3) {
    for (key in names(objects)) {
      filename <- paste0(key,version,".rds")
      got <- readRDS(paste0("out-",filename))
      ref <- readRDS(filename)
      if (!identical(got,ref)) {
        print(all.equal(got,ref))
        stop("R equality failed for ",filename)
      }
      stopifnot(isS4(got) == isS4(ref))
      stopifnot(infoRDS(paste0("out-",filename))$version == 5-version)
    }
    got_bc <- readRDS(paste0("out-closure_bc", version, ".rds"))
    stopifnot(identical(got_bc(3, 4), 14))

    got_shared <- readRDS(paste0("out-env_shared", version, ".rds"))
    stopifnot(is.environment(got_shared$first),
              identical(got_shared$first, got_shared$second),
              identical(got_shared$first$self, got_shared$first),
              identical(parent.env(got_shared$first), emptyenv()),
              identical(got_shared$first$x, 1:5),
              identical(got_shared$first$label, "shared"))

    got_locked <- readRDS(paste0("out-env_locked", version, ".rds"))
    stopifnot(is.environment(got_locked),
              environmentIsLocked(got_locked),
              identical(got_locked$k, 42L))

    got_s4_env <- readRDS(paste0("out-s4_env", version, ".rds"))
    stopifnot(isS4(got_s4_env),
              is(got_s4_env, "EnvS4"),
              is.environment(got_s4_env),
              identical(got_s4_env@name, "env-s4"),
              identical(got_s4_env$v, 99))

    e <- new.env(parent=emptyenv())
    stopifnot(identical(load(paste0("out-bundle",version,".rda"),envir=e),c("a","b","c","d")),
              identical(e$a,objects$iris), identical(e$b,objects$mtcars),
              identical(e$c,objects$times), identical(e$d,objects$s4_pure),
              isS4(e$d))
  }
  projected <- readRDS("projection.rds")
  stopifnot(identical(projected,objects$iris[c("Species","Sepal.Width")]),
            identical(readRDS("row-id.rds"), objects$mtcars[c("mpg","hp")]),
            identical(readRDS("time.rds"), objects$times[c("ts","cat")]),
            identical(readRDS("extracted.rds"),objects$mtcars))
  made <- readRDS("made.rds")
  stopifnot(is.data.frame(made), nrow(made)==3L, ncol(made)==5L,
            identical(made$id, c(7L,NA_integer_,9L)),
            identical(made$site,ordered(c("南",NA,"北"),levels=c("北","南"))),
            inherits(made$day,"Date"), is.na(made$day[2]),
            inherits(made$time,"POSIXct"), as.numeric(made$time[1])==0.125,
            identical(attr(made$time,"tzone"),"UTC"),
            identical(made$reading,c(1.25,NA_real_,NaN)))
  made_s4 <- readRDS("made_s4.rds")
  stopifnot(length(made_s4) == 2L,
            isS4(made_s4[[1]]), is(made_s4[[1]], "MoonSample"),
            identical(made_s4[[1]], new("MoonSample",
              id = c(1L, 2L, NA_integer_), label = c("alpha", "β"))),
            isS4(made_s4[[2]]), is(made_s4[[2]], "MoonMeasured"),
            identical(made_s4[[2]], new("MoonMeasured",
              c(12.5, NA_real_, 18.0), unit = "degC")))
  paste(R.version.string,"verified",(length(objects)+3)*2,"RDS round trips (including S4, closures, bytecode & envs), 2 workspaces, projection, extraction and independent MoonBit output")
}
