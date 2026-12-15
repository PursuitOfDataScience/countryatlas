test_that("gini matches known values", {
  expect_equal(gini(c(5, 5, 5)), 0)
  expect_equal(gini(c(0, 0, 1)), 2 / 3)
  # Integer weights replicate values.
  expect_equal(gini(c(1, 5), weights = c(3, 1)), gini(c(1, 1, 1, 5)))
  expect_true(is.na(gini(numeric(0))))
  expect_equal(gini(c(1, NA, 1)), 0)
  expect_error(gini(c(1, 2), weights = c(-1, 1)), class = "countryatlas_error")
})

test_that("theil is zero at equality and decomposes exactly", {
  expect_equal(theil(c(4, 4, 4)), 0)
  x <- c(1, 2, 8, 9, 30, 40)
  g <- c("a", "a", "b", "b", "c", "c")
  w <- c(1, 2, 1, 2, 1, 2)
  dec <- theil(x, weights = w, groups = g)
  expect_named(dec, c("component", "value", "share"))
  total <- dec$value[dec$component == "total"]
  expect_equal(total,
               dec$value[dec$component == "between"] +
                 dec$value[dec$component == "within"])
  expect_equal(total, theil(x, weights = w))
  expect_gt(total, 0)
  expect_warning(theil(c(0, 1, 2)), class = "countryatlas_warning")
})

test_that("theil shares are NA (not NaN) at perfect equality", {
  dec <- theil(c(5, 5, 5, 5), groups = c("a", "a", "b", "b"))
  expect_equal(dec$value, c(0, 0, 0))
  expect_true(all(is.na(dec$share)))
  expect_false(any(is.nan(dec$share)))
})

# Same reasoning as the spdep cross-validation in test-spatial-stats.R: gini()
# and theil() are formulas that can be subtly wrong and still look plausible,
# and the existing tests check small hand-computed cases plus "weighted differs
# from unweighted" -- neither of which would catch a weighting or decomposition
# error. There is no reference package worth a dependency here, so the
# references are written out from the definitions.

test_that("gini and theil match their definitions", {
  set.seed(7)
  # Gini as the mean absolute difference over twice the mean.
  gini_ref <- function(x) {
    x <- sort(x[is.finite(x) & x > 0]); n <- length(x)
    sum(outer(x, x, function(a, b) abs(a - b))) / (2 * n^2 * mean(x))
  }
  # Theil T as the mean of (x/xbar) log(x/xbar).
  theil_ref <- function(x) {
    x <- x[is.finite(x) & x > 0]; r <- x / mean(x); mean(r * log(r))
  }
  snap_gdp <- stats::na.omit(world_snapshot$countries$gdp_per_capita)
  cases <- list(
    uniform   = rep(5, 20),               # degenerate: both must be 0
    lognormal = exp(stats::rnorm(200)),
    pareto    = (1 - stats::runif(200))^(-1 / 1.5),
    two_point = c(rep(1, 90), rep(100, 10)),
    snapshot  = snap_gdp)
  for (nm in names(cases)) {
    x <- cases[[nm]]
    expect_equal(gini(x), gini_ref(x), tolerance = 1e-12, info = nm)
    expect_equal(theil(x), theil_ref(x), tolerance = 1e-12, info = nm)
  }
  expect_equal(gini(cases$uniform), 0)
  expect_equal(theil(cases$uniform), 0)
})

test_that("the weighted and decomposed paths match their definitions too", {
  set.seed(11)
  gini_w <- function(x, w) {
    mu <- sum(w * x) / sum(w)
    sum(outer(w, w) * outer(x, x, function(a, b) abs(a - b))) /
      (2 * sum(w)^2 * mu)
  }
  theil_w <- function(x, w) {
    mu <- sum(w * x) / sum(w); r <- x / mu
    sum(w * r * log(r)) / sum(w)
  }
  x <- exp(stats::rnorm(80)); w <- stats::runif(80, 1, 100)
  expect_equal(gini(x, weights = w), gini_w(x, w), tolerance = 1e-12)
  expect_equal(theil(x, weights = w), theil_w(x, w), tolerance = 1e-12)
  # Unit weights must reproduce the unweighted answer exactly.
  expect_equal(gini(x, weights = rep(1, length(x))), gini(x))
  expect_equal(theil(x, weights = rep(1, length(x))), theil(x))

  # Theil's decomposition, on real population-weighted GDP by continent.
  s <- world_snapshot$countries
  ok <- !is.na(s$gdp_per_capita) & !is.na(s$population) & !is.na(s$continent)
  xv <- s$gdp_per_capita[ok]; wv <- s$population[ok]; gv <- s$continent[ok]
  mu <- sum(wv * xv) / sum(wv)
  gs <- split(seq_along(xv), gv)
  share <- function(i) sum(wv[i]) / sum(wv)
  mug <- function(i) sum(wv[i] * xv[i]) / sum(wv[i])
  between <- sum(vapply(gs, function(i) share(i) * (mug(i) / mu) *
                          log(mug(i) / mu), numeric(1)))
  within <- sum(vapply(gs, function(i) {
    tg <- sum(wv[i] * (xv[i] / mug(i)) * log(xv[i] / mug(i))) / sum(wv[i])
    share(i) * (mug(i) / mu) * tg
  }, numeric(1)))

  out <- theil(xv, weights = wv, groups = gv)
  expect_equal(out$value[out$component == "between"], between, tolerance = 1e-12)
  expect_equal(out$value[out$component == "within"], within, tolerance = 1e-12)
  # The identity the decomposition exists for.
  expect_equal(out$value[out$component == "total"], between + within,
               tolerance = 1e-12)
  expect_equal(sum(out$share[out$component != "total"]), 1, tolerance = 1e-12)
})

test_that("gini and theil say why they return NA", {
  skip_slow_on_cran()
  # Both carried a comment stating the convention -- "NA plus a word about why
  # (as for zero weights)" -- while the line beneath returned NA in silence for
  # exactly those cases, so an all-zero column and zero weights came back
  # indistinguishable from a missing input.
  expect_warning(g0 <- gini(rep(0, 6)), class = "countryatlas_undefined_index")
  expect_true(is.na(g0))
  expect_warning(gini(rep(0, 6)), "Every value is zero")
  expect_warning(gw <- gini(c(1, 2, 3), weights = c(0, 0, 0)),
                 class = "countryatlas_undefined_index")
  expect_true(is.na(gw))
  expect_warning(gini(c(1, 2, 3), weights = c(0, 0, 0)), "sum to zero")
  expect_warning(tw <- theil(c(1, 2, 3), weights = c(0, 0, 0)),
                 class = "countryatlas_undefined_index")
  expect_true(is.na(tw))

  # Perfect equality is 0, not undefined, and stays silent.
  expect_silent(g <- gini(rep(5, 6)))
  expect_equal(g, 0)
  expect_silent(t <- theil(rep(5, 6)))
  expect_equal(t, 0)
  # Ordinary values are unaffected.
  expect_silent(expect_equal(gini(c(1, 2, 3, 4)), 0.25))
  expect_silent(expect_gt(theil(c(1, 2, 3, 4)), 0))
})

test_that("theil returns NA rather than NaN when all weights are zero", {
  # is.na() is TRUE for NaN as well, so it cannot tell the fixed NA from the
  # NaN the bug produced -- assert the exact value.
  # And both now say which degenerate case it was, rather than returning a
  # bare NA indistinguishable from a missing input.
  expect_warning(t0 <- theil(c(1, 2, 3), weights = c(0, 0, 0)),
                 class = "countryatlas_undefined_index")
  expect_identical(t0, NA_real_)
  expect_warning(g0 <- gini(c(1, 2, 3), weights = c(0, 0, 0)),
                 class = "countryatlas_undefined_index")
  expect_identical(g0, NA_real_)
})

test_that("theil(na.rm = FALSE) does not break its decomposition on a missing group", {
  # The row stayed in `total` and fell out of both components.
  x <- c(1, 2, 3, 4)
  g <- c("a", "a", NA, "b")
  expect_true(is.na(theil(x, groups = g, na.rm = FALSE)))
  # na.rm = TRUE drops the row from all three, so the identity holds.
  d <- theil(x, groups = g)
  expect_equal(d$value[1], d$value[2] + d$value[3])
  expect_equal(d$share[2] + d$share[3], 1)
})

test_that("inequality() on one value returns NA rows instead of dying", {
  # p90_p10 went through stats::approx(), which refuses to interpolate one
  # point: inequality(5) died with "need at least two non-NA values". The help
  # promises NA for a measure that is undefined on the data.
  for (x in list(5, c(5, NA))) {
    out <- inequality(x)
    expect_identical(nrow(out), 7L)
    expect_true(is.na(out$value[out$measure == "p90_p10"]))
  }
  expect_true(is.na(inequality(c(5, 9), weights = c(1, 0))$value[7L]))
  # Two values still give the ratio.
  expect_equal(inequality(c(10, 40), measures = "p90_p10")$value, 4)
})
