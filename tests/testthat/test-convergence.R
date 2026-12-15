test_that("beta_convergence detects convergence in a synthetic panel", {
  set.seed(1)
  start <- runif(30, 6, 11)
  growth <- 0.05 - 0.004 * start + rnorm(30, 0, 0.001)
  panel <- data.frame(
    iso3c = rep(sprintf("C%02d", 1:30), each = 2),
    year = rep(c(2000L, 2020L), 30),
    gdp = as.vector(rbind(exp(start), exp(start + growth * 20)))
  )
  out <- beta_convergence(panel, gdp)
  expect_equal(nrow(out), 1L)
  expect_lt(out$beta, 0)
  expect_lt(out$p_value, 0.01)
  expect_gt(out$speed, 0)
  expect_gt(out$half_life, 0)
  expect_equal(out$n, 30L)
  expect_s3_class(attr(out, "model"), "lm")
})

test_that("beta_convergence errors with too few countries", {
  panel <- data.frame(iso3c = rep(c("A", "B"), each = 2),
                      year = rep(c(2000L, 2020L), 2), gdp = c(1, 2, 3, 4))
  expect_error(beta_convergence(panel, gdp), class = "countryatlas_error")
})

test_that("sigma_convergence reports per-year dispersion", {
  df <- data.frame(
    iso3c = rep(c("A", "B", "C"), 2),
    year = rep(c(2000L, 2010L), each = 3),
    gdp = c(1, 10, 100, 2, 11, 60)
  )
  out <- sigma_convergence(df, gdp)
  expect_named(out, c("year", "n", "sigma"))
  expect_equal(out$year, c(2000L, 2010L))
  expect_lt(out$sigma[2], out$sigma[1])   # dispersion falls
  cv <- sigma_convergence(df, gdp, measure = "cv")
  expect_true(all(cv$sigma > 0))
})

test_that("sigma_convergence explains an empty or blank series", {
  skip_slow_on_cran()
  # The positive-value filter is documented (`n` counts what survived), but two
  # of its outcomes were not: an all-non-positive column came back as a 0-row
  # tibble, and a year with one country got sigma = NA from sd() -- both in
  # silence, so an empty or blank convergence series looked like a result.
  mk <- function(n_c, n_y, val) do.call(rbind, lapply(seq_len(n_y), function(i)
    data.frame(iso3c = paste0("C", seq_len(n_c)), year = 1999L + i, v = val)))

  expect_warning(z <- sigma_convergence(mk(6, 5, 0), v),
                 class = "countryatlas_no_positive")
  expect_equal(nrow(z), 0L)
  expect_named(z, c("year", "n", "sigma"))         # shape is still the contract

  expect_warning(one <- sigma_convergence(mk(1, 3, 1), v),
                 class = "countryatlas_thin_year")
  expect_equal(nrow(one), 3L)
  expect_true(all(is.na(one$sigma)))
  # Both agreements sit on the count, in the singular as well as the plural.
  expect_warning(sigma_convergence(mk(1, 3, 1), v),
                 "3 years have fewer than two countries")
  thin1 <- rbind(data.frame(iso3c = "C1", year = 2000L, v = 5),
                 data.frame(iso3c = paste0("C", 1:4), year = 2001L, v = 1:4))
  expect_warning(sigma_convergence(thin1, v),
                 "1 year has fewer than two countries")

  # An ordinary panel is silent on both measures.
  ok <- mk(6, 5, c(1, 2, 3, 4, 5, 6))
  expect_silent(s <- sigma_convergence(ok, v))
  expect_equal(nrow(s), 5L)
  expect_true(all(is.finite(s$sigma)))
  expect_silent(sigma_convergence(ok, v, measure = "cv"))
})

test_that("a stray undated row does not drop a country from beta convergence", {
  skip_slow_on_cran()
  set.seed(3)
  iso <- sprintf("C%02d", 1:12)
  d <- expand.grid(iso3c = iso, year = c(2000L, 2020L), stringsAsFactors = FALSE)
  d$v <- exp(stats::runif(nrow(d), 6, 11))
  n0 <- suppressWarnings(beta_convergence(d, v))$n
  d2 <- rbind(d, data.frame(iso3c = "C01", year = NA_integer_, v = 500))
  expect_equal(suppressWarnings(beta_convergence(d2, v))$n, n0)
})

test_that("sigma_convergence() reports no phantom NA year", {
  d <- data.frame(iso3c = c("A", "B", "C", "A", "B"),
                  year = c(2000, 2000, 2000, NA, NA), v = c(1, 2, 3, 4, 5))
  s <- sigma_convergence(d, v)
  expect_equal(s$year, 2000)
  expect_false(anyNA(s$year))
})
