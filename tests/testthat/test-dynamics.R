# Distribution dynamics (R/dynamics.R).

test_that("a two-state chain has its known steady state and passage times", {
  # P = [[0.9, 0.1], [0.2, 0.8]]: pi = (2/3, 1/3); first passage 1 -> 2 takes
  # 1 / 0.1 = 10 steps and 2 -> 1 takes 1 / 0.2 = 5; recurrence is 1 / pi.
  p <- matrix(c(0.9, 0.2, 0.1, 0.8), 2)
  pi <- countryatlas:::ergodic_distribution(p)
  expect_equal(pi, c(2, 1) / 3)
  m <- countryatlas:::first_passage(p, pi)
  expect_equal(m, matrix(c(1.5, 5, 10, 3), 2))
})

test_that("transition_matrix() counts a deterministic permutation panel", {
  skip_slow_on_cran()
  # Four countries trade places each year in a fixed cycle, so with two
  # classes every country alternates between them: P is the swap.
  iso <- c("AAA", "BBB", "CCC", "DDD")
  pan <- do.call(rbind, lapply(0:5, function(t) {
    data.frame(iso3c = iso, year = 2000 + t,
               v = c(1, 2, 3, 4)[((seq_along(iso) + 2 * t - 1) %% 4) + 1])
  }))
  tm <- transition_matrix(pan, v, n_classes = 2)
  expect_named(tm, c("from", "to", "n", "p"))
  expect_equal(tm$p, c(0, 1, 1, 0))
  expect_equal(sum(tm$n), 4L * 5L)
  expect_equal(attr(tm, "ergodic"), c(0.5, 0.5))
  # step = 2 sees the cycle come back: everyone stays in their class.
  tm2 <- transition_matrix(pan, v, n_classes = 2, step = 2)
  expect_equal(tm2$p, c(1, 0, 0, 1))
  # A gap gives no transition rather than a longer one.
  gap <- pan[pan$year != 2002, ]
  expect_equal(sum(transition_matrix(gap, v, n_classes = 2)$n), 4L * 3L)
  expect_error(transition_matrix(rbind(pan, pan), v), "more than one row")
})

test_that("relative classes are fixed across years", {
  # Everyone doubles every year: relative to the mean nothing moves.
  pan <- expand.grid(iso3c = c("AAA", "BBB", "CCC", "DDD"), year = 2000:2004,
                     stringsAsFactors = FALSE)
  base <- c(AAA = 1, BBB = 2, CCC = 4, DDD = 8)
  pan$v <- base[pan$iso3c] * 2^(pan$year - 2000)
  tm <- transition_matrix(pan, v, n_classes = 2, classes = "relative")
  expect_equal(tm$p, c(1, 0, 0, 1))
  # The pooled breaks, in units of the year's mean, the same for every year.
  br <- attr(tm, "breaks")
  expect_named(br, c("year", "class", "lower", "upper"))
  expect_identical(nrow(br), 2L * 5L)
  expect_equal(br$lower[br$year == 2000], br$lower[br$year == 2004])
})

test_that("spatial_markov() conditions on the neighbours and tests homogeneity", {
  skip_slow_on_cran()
  set.seed(11)
  iso <- countryatlas::world_snapshot$countries$iso3c
  pan <- expand.grid(iso3c = iso, year = 2010:2014, stringsAsFactors = FALSE)
  pan$v <- exp(stats::rnorm(nrow(pan)))
  sm <- spatial_markov(pan, v, n_classes = 3)
  expect_named(sm, c("lag_class", "from", "to", "n", "p"))
  expect_setequal(unique(sm$lag_class), 1:3)
  test <- attr(sm, "test")
  expect_identical(test$statistic, c("LR", "Q"))
  expect_true(all(test$df > 0))
  # Values drawn independently of the neighbours: no evidence against
  # homogeneity at the usual level.
  expect_true(all(test$p_value > 0.01))
  # The conditional counts add up to the pooled ones.
  pooled <- attr(sm, "pooled")
  agg <- stats::aggregate(n ~ from + to, data = sm, FUN = sum)
  agg <- agg[order(agg$to, agg$from), ]
  expect_equal(agg$n, pooled$n[order(pooled$to, pooled$from)])
})

test_that("rank_mobility() reads an unchanged and a reversed ranking", {
  pan <- data.frame(iso3c = rep(c("AAA", "BBB", "CCC", "DDD", "EEE"), 2),
                    year = rep(c(2000, 2010), each = 5),
                    v = c(1:5, 1:5))
  same <- rank_mobility(pan, v, 2000, 2010, k = 1)
  expect_equal(same$tau, 1)
  expect_equal(same$share_moved, 0)
  pan$v[6:10] <- 5:1
  flip <- rank_mobility(pan, v, 2000, 2010, k = 1)
  expect_equal(flip$tau, -1)
  expect_equal(flip$share_moved, 0.8)   # the middle country stays put
  expect_error(rank_mobility(pan[1:4, ], v, 2000, 2010), "both years")
})

test_that("tied values keep every class meaning the same rank band", {
  skip_slow_on_cran()
  # Ten countries whose order never changes, the bottom four tied at zero in
  # the second year: cutting at unique(quantile()) merged two classes and
  # renumbered the rest, so 8 of 10 countries "moved" a class down.
  d <- data.frame(iso3c = rep(c("AFG", "AGO", "ALB", "ARG", "AUS",
                                "AUT", "BEL", "BRA", "CAN", "CHE"), 2),
                  year = rep(2000:2001, each = 10),
                  v = c(1:10, 0, 0, 0, 0, 5:10))
  m <- tryCatch(transition_matrix(d, v), message = identity)
  expect_s3_class(m, "countryatlas_tied_classes")
  expect_match(cli::ansi_strip(conditionMessage(m)),
               "2001: 4 countries share one value", fixed = TRUE)
  expect_no_warning(expect_message(r <- transition_matrix(d, v),
                                   class = "countryatlas_tied_classes"))
  # Only the two whose class the tie merged move (ALB and ARG, from 2 to 1).
  expect_identical(sum(r$n[r$from != r$to]), 2L)
  expect_identical(r$n[r$from == 2 & r$to == 1], 2L)
  expect_identical(sum(r$n[r$from == r$to & r$from > 2]), 6L)
  br <- attr(r, "breaks")
  expect_identical(nrow(br), 10L)
  expect_equal(br$upper[br$year == 2001 & br$class == 1], 0)
  # Without ties, the classes of cutting at the quantiles, and no message.
  d$v[11:20] <- c(1:10) * 2
  expect_silent(same <- transition_matrix(d, v))
  expect_identical(sum(same$n[same$from != same$to]), 0L)
  # A tie inside one class is not reported: nothing straddles.
  d$v[11:20] <- c(1, 1, 3:10)
  expect_silent(transition_matrix(d, v))
})

test_that("rank classes are the quantile cut wherever values are distinct", {
  skip_slow_on_cran()
  # The rank rule reproduces cut(v, quantile(v, probs), include.lowest = TRUE)
  # for distinct values. (Where (n - 1) k / K is a whole number, type 7
  # quantiles can land a rounding error below an order statistic and leave a
  # class empty; the rank rule gives the exact band there.)
  rank_classes <- countryatlas:::rank_classes
  set.seed(3)
  for (i in 1:300) {
    n <- sample(5:40, 1)
    k <- sample(2:min(n, 7), 1)
    v <- stats::rnorm(n)
    rc <- rank_classes(v, k)$class
    ex <- pmax(1L, as.integer(ceiling(round((rank(v) - 1) * k / (n - 1), 9))))
    expect_identical(rc, ex)
    if ((n - 1) %% k) {
      br <- stats::quantile(v, seq(0, 1, length.out = k + 1), names = FALSE)
      expect_identical(rc, as.integer(cut(v, br, include.lowest = TRUE)))
    }
  }
  # Every class is used, in order, and ties share one.
  expect_identical(rank_classes(c(5, 1, 3, 2, 4, 6), 3)$class,
                   c(3L, 1L, 2L, 1L, 2L, 3L))
  tied <- rank_classes(c(0, 0, 0, 0, 5:10), 5)
  expect_identical(tied$class, c(1L, 1L, 1L, 1L, 3L, 3L, 4L, 4L, 5L, 5L))
  expect_identical(tied$straddle, c(rep(TRUE, 4), rep(FALSE, 6)))
})

test_that("spatial_markov() classes its lags by the same rank rule", {
  skip_slow_on_cran()
  set.seed(5)
  iso <- countryatlas::world_snapshot$countries$iso3c
  pan <- expand.grid(iso3c = iso, year = 2010:2012, stringsAsFactors = FALSE)
  pan$v <- exp(stats::rnorm(nrow(pan)))
  # A floor: half the countries at zero in 2011, across the first boundary.
  pan$v[pan$year == 2011][seq(1, length(iso), by = 2)] <- 0
  m <- tryCatch(spatial_markov(pan, v, n_classes = 3), message = identity)
  expect_s3_class(m, "countryatlas_tied_classes")
  sm <- suppressMessages(spatial_markov(pan, v, n_classes = 3))
  br <- attr(sm, "breaks")
  expect_setequal(unique(br$year), 2010:2012)
  # Classes are rank bands, so a lagged class is never empty for want of a
  # break: every lag class holds transitions.
  expect_true(all(tapply(sm$n, sm$lag_class, sum) > 0))
})

test_that("the dynamics verbs refuse a fractional count and say when nothing moves", {
  skip_slow_on_cran()
  d <- data.frame(iso3c = rep(c("FRA", "DEU", "ITA"), 2),
                  year = rep(2000:2001, each = 3), v = 1:6)
  # n_classes = 2.7 silently became two classes; step = 2.5 matched no year.
  expect_error(transition_matrix(d, v, n_classes = 2.7),
               "n_classes. must be a whole number")
  expect_error(transition_matrix(d, v, step = 2.5), "step. must be a whole number")
  expect_error(spatial_markov(d, v, n_classes = 2.5), "whole number")
  expect_error(spatial_markov(d, v, step = 1.5), "whole number")
  expect_silent(transition_matrix(d, v, n_classes = 2))
  # One year has no transitions: both verbs say so, with one class.
  s <- countryatlas::world_snapshot$countries
  one <- data.frame(iso3c = s$iso3c, year = 2024, v = s$gdp_per_capita)
  expect_warning(r <- spatial_markov(one, v, n_classes = 3),
                 class = "countryatlas_no_transitions")
  expect_identical(sum(r$n), 0L)
  expect_warning(transition_matrix(one, v, n_classes = 3),
                 class = "countryatlas_no_transitions")
  # rank_mobility() comparing a year with itself is refused, not tau = 1.
  pan <- data.frame(iso3c = rep(c("AAA", "BBB", "CCC"), 2),
                    year = rep(c(2000, 2010), each = 3), v = 1:6)
  expect_error(rank_mobility(pan, v, 2000, 2000), "different years")
  # The zero-row leg.
  z <- transition_matrix(d[0, ], v, n_classes = 2)
  expect_identical(sum(z$n), 0L)
  expect_identical(nrow(attr(z, "breaks")), 0L)
})
