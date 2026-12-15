test_that("correlate_indicators computes pairwise correlations with n", {
  df <- data.frame(iso3c = c("A", "B", "C", "D"),
                   x = c(1, 2, 3, 4), y = c(2, 4, 6, 8), z = c(4, 3, 2, 1))
  out <- correlate_indicators(df, x, y, z)
  expect_named(out, c("var_x", "var_y", "r", "n"))
  expect_equal(nrow(out), 3L)          # 3 pairs
  xy <- out[out$var_x == "x" & out$var_y == "y", ]
  expect_equal(xy$r, 1)
  expect_equal(xy$n, 4L)
  xz <- out[out$var_x == "x" & out$var_y == "z", ]
  expect_equal(xz$r, -1)
})

test_that("correlate_indicators auto-selects numeric columns and respects min_n", {
  out <- correlate_indicators(world_snapshot$countries)
  expect_true(all(c("var_x", "var_y", "r", "n") %in% names(out)))
  expect_gt(nrow(out), 2L)
  expect_true(all(out$n <= nrow(world_snapshot$countries)))
  # Pairwise-complete: NA-heavy pairs below min_n come back NA.
  df <- data.frame(iso3c = c("A", "B", "C"), x = c(1, 2, NA), y = c(1, NA, 3))
  out2 <- correlate_indicators(df, x, y, min_n = 3)
  expect_true(is.na(out2$r))
  expect_equal(out2$n, 1L)
})

test_that("correlate_indicators validates its inputs", {
  df <- data.frame(iso3c = "A", x = 1)
  expect_error(correlate_indicators(df), class = "countryatlas_error")
  df2 <- data.frame(iso3c = c("A", "B"), x = c(1, 2), y = c("a", "b"))
  expect_error(correlate_indicators(df2, x, y), class = "countryatlas_error")
})

test_that("correlate_indicators(by_year = TRUE) gives one table per year", {
  snap <- countryatlas::world_snapshot$countries
  pan <- rbind(transform(snap, year = 2020),
               transform(snap, year = 2021, gdp_per_capita = -gdp_per_capita))
  expect_silent(out <- correlate_indicators(pan, gdp_per_capita,
                                            life_expectancy, by_year = TRUE))
  expect_identical(names(out), c("year", "var_x", "var_y", "r", "n"))
  expect_equal(out$year, c(2020, 2021))
  # Each year is its own cross-section: the flipped year flips the sign,
  # which pooling to the earliest year would have hidden.
  expect_equal(out$r[1], -out$r[2])
  expect_error(correlate_indicators(snap, by_year = TRUE), "year")
  expect_error(correlate_indicators(pan, by_year = NA), "by_year")
})

test_that("correlate_indicators(weight =) matches a weighted covariance", {
  snap <- countryatlas::world_snapshot$countries
  out <- correlate_indicators(snap, gdp_per_capita, life_expectancy,
                              weight = population)
  ok <- is.finite(snap$gdp_per_capita) & is.finite(snap$life_expectancy) &
    is.finite(snap$population) & snap$population > 0
  ref <- stats::cov.wt(cbind(snap$gdp_per_capita[ok], snap$life_expectancy[ok]),
                       wt = snap$population[ok], cor = TRUE)$cor[1, 2]
  expect_equal(out$r, ref, tolerance = 1e-12)
  expect_identical(out$n, sum(ok))
  # Equal weights give the unweighted answer.
  snap$one <- 1
  expect_equal(correlate_indicators(snap, gdp_per_capita, life_expectancy,
                                    weight = one)$r,
               correlate_indicators(snap, gdp_per_capita, life_expectancy)$r,
               tolerance = 1e-12)
  expect_equal(correlate_indicators(snap, gdp_per_capita, life_expectancy,
                                    weight = one, method = "spearman")$r,
               correlate_indicators(snap, gdp_per_capita, life_expectancy,
                                    method = "spearman")$r,
               tolerance = 1e-12)
  expect_error(correlate_indicators(snap, weight = nope), "nope")
})
