# Measure the three budgets and fail when one is over its ceiling.
#
# 5.0.0's ceilings (L1, T6) are set against CRAN's slowest flavour, which in
# December 2026 was r-oldrel-macos-x86_64 at 692 s, and the target of at most
# 500 s there: CRAN-mode tests 25 s, the vignettes 20 s of CPU, the whole
# --as-cran check 4 min, each scaled by COUNTRYATLAS_BUDGET_SCALE for the
# runner. Vignette time is CPU, per vignette, because that is what scales onto
# CRAN's machines: they ran the vignettes at 2.6 times the local CPU.
scale <- as.numeric(Sys.getenv("COUNTRYATLAS_BUDGET_SCALE", "1"))
budget <- c(tests = 25, vignettes = 20, check = 240) * scale
took <- c(tests = NA, vignettes = NA, check = NA)

# CRAN-mode tests: NOT_CRAN unset, so skip_on_cran() skips as it does there.
# test_dir() rather than test_local(), which sets NOT_CRAN=true itself and so
# timed the whole suite.
Sys.unsetenv("NOT_CRAN")
took[["tests"]] <- system.time(
  testthat::test_dir("tests/testthat", package = "countryatlas",
                     load_package = "source", reporter = "summary",
                     stop_on_failure = TRUE)
)[["elapsed"]]

# Each vignette rendered on its own, in this session (the package is loaded
# from source above), timed in CPU seconds.
vignettes <- list.files("vignettes", pattern = "[.]Rmd$", full.names = TRUE)
cpu <- vapply(vignettes, function(f) {
  t <- system.time(rmarkdown::render(f, output_dir = tempfile("vig"),
                                     quiet = TRUE, envir = new.env()))
  t[["user.self"]] + t[["sys.self"]]
}, numeric(1))
print(data.frame(vignette = basename(vignettes), cpu_seconds = round(cpu, 1)),
      row.names = FALSE)
took[["vignettes"]] <- sum(cpu)

took[["check"]] <- system.time(
  rcmdcheck::rcmdcheck(".", args = c("--as-cran", "--no-manual"),
                       error_on = "never", quiet = TRUE)
)[["elapsed"]]

report <- data.frame(step = names(took), seconds = round(took, 1),
                     budget = round(budget[names(took)], 1),
                     over = took > budget[names(took)])
print(report, row.names = FALSE)
if (any(report$over)) {
  stop("Over budget: ", paste(report$step[report$over], collapse = ", "),
       ". Mark slow tests with skip_slow_on_cran(), or move long vignette ",
       "material to a pkgdown-only article.", call. = FALSE)
}
