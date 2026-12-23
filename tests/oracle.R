# Run with Rscript via tests/interop.mjs, or source inside WebR.
# No third-party R packages or redistributed fixtures.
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
  matrix_column = data.frame(id=1:3, values=I(matrix(1:6,3,2)))
)
generate <- function() {
  for (version in 2:3) for (key in names(objects)) {
    saveRDS(objects[[key]], paste0(key, version, ".rds"), version=version,
            compress = version == 3)
  }
  a <- objects$iris
  b <- objects$mtcars
  c <- objects$times
  for (version in 2:3) save(a,b,c,file=paste0("bundle",version,".rda"),
                           version=version, compress=version==3)
  saveRDS(function() invisible(NULL), "unsupported.rds")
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
      stopifnot(infoRDS(paste0("out-",filename))$version == 5-version)
    }
    e <- new.env(parent=emptyenv())
    stopifnot(identical(load(paste0("out-bundle",version,".rda"),envir=e),c("a","b","c")),
              identical(e$a,objects$iris), identical(e$b,objects$mtcars),
              identical(e$c,objects$times))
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
  paste(R.version.string,"verified",length(objects)*2,"RDS round trips, 2 workspaces, projection, extraction and independent MoonBit output")
}
