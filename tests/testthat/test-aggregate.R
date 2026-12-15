test_that("per_capita divides by a supplied population column", {
  df <- data.frame(iso3c = c("USA", "CHN"), year = 2020L,
                   co2 = c(5e6, 1e7), pop = c(331e6, 1402e6))
  out <- per_capita(df, co2, pop)
  expect_true("co2_per_capita" %in% names(out))
  expect_equal(out$co2_per_capita, df$co2 / df$pop)
})

test_that("per_capita reports a failed population fetch clearly", {
  skip_slow_on_cran()
  # Regression: fetch_wdi() degrades to a keys-only tibble when the World Bank
  # fetch fails (a timeout, say), and per_capita() then died on an opaque
  # vctrs error -- "Can't subset columns that don't exist: `.wdj_pop`".
  local_mocked_bindings(
    fetch_wdi = function(...) {
      tibble::tibble(iso3c = character(), iso2c = character(),
                     country = character(), year = integer())
    }
  )
  df <- data.frame(iso3c = c("USA", "CHN"), year = 2020L, co2 = c(5e6, 1e7))
  expect_error(per_capita(df, co2), class = "countryatlas_error")
  expect_error(per_capita(df, co2), "Could not fetch population")
  # A panel-free frame takes the other join branch; same clean error.
  expect_error(per_capita(df[, c("iso3c", "co2")], co2),
               "Could not fetch population")
  # An explicit pop column never touches the network.
  expect_no_error(per_capita(cbind(df, pop = c(331e6, 1402e6)), co2, pop))
})

test_that("aggregate_regions rolls up with sum and weighted mean", {
  skip_slow_on_cran()
  df <- data.frame(
    iso3c = c("USA", "CAN", "BRA"),
    region = c("NA", "NA", "LAC"),
    gdp = c(21, 1.7, 1.4),
    pop = c(331, 38, 213)
  )
  s <- aggregate_regions(df, gdp, by = "region", fun = "sum")
  expect_equal(s$gdp[s$region == "NA"], 22.7)

  w <- aggregate_regions(df, gdp, by = "region", fun = "weighted_mean", weight = pop)
  expect_equal(
    w$gdp[w$region == "NA"],
    stats::weighted.mean(c(21, 1.7), c(331, 38))
  )
  expect_error(aggregate_regions(df, gdp, fun = "weighted_mean"),
               class = "countryatlas_error")
})

test_that("share_of_world adds a share column (single year)", {
  skip_slow_on_cran()
  df <- data.frame(iso3c = c("USA", "CHN", "IND"), co2 = c(5, 10, 5))
  out <- share_of_world(df, co2)
  expect_true("co2_share" %in% names(out))
  expect_equal(out$co2_share, c(0.25, 0.5, 0.25))
})

test_that("share_of_world operates within year for panels", {
  df <- data.frame(
    iso3c = rep(c("USA", "CHN"), 2),
    year  = rep(c(2000L, 2001L), each = 2),
    co2   = c(5, 15, 10, 30)
  )
  out <- share_of_world(df, co2)
  # Within 2000: 5/(5+15)=0.25, 15/20=0.75
  expect_equal(out$co2_share[out$year == 2000], c(0.25, 0.75))
  # Within 2001: 10/(10+30)=0.25, 30/40=0.75
  expect_equal(out$co2_share[out$year == 2001], c(0.25, 0.75))
})

test_that("share_of_world handles NA values", {
  df <- data.frame(iso3c = c("A", "B", "C"), v = c(1, NA, 2))
  out <- share_of_world(df, v)
  expect_equal(out$v_share, c(1/3, NA, 2/3))
})

test_that("share_of_world errors on missing column", {
  expect_error(share_of_world(data.frame(x = 1), y),
               class = "countryatlas_error")
})

# A group with no non-missing value has nothing to aggregate, and every base
# function got that wrong differently: sum() returned 0, mean() NaN,
# min()/max() -Inf/Inf with a warning, weighted.mean() NaN. "This region's
# total is 0" is a claim, not an absence -- and this package exists to handle
# missing country data honestly. .safe_min/.safe_max already returned NA; now
# every `fun` does.

test_that("a group with no data aggregates to NA, not 0", {
  skip_slow_on_cran()
  mix <- tibble::tibble(iso3c = c("A", "B", "C", "D"),
                        region = c("X", "X", "Y", "Y"),
                        g = c(1, 3, NA, NA), w = c(1, 1, 1, 1))
  # min_coverage = 0 isolates the empty-group contract from the coverage
  # rule, which would withhold Y anyway and say so.
  for (fn in c("sum", "mean", "median", "min", "max")) {
    out <- aggregate_regions(mix, g, by = "region", fun = fn, min_coverage = 0)
    expect_identical(out$g[out$region == "Y"], NA_real_, info = fn)
    expect_false(is.na(out$g[out$region == "X"]))          # X still aggregates
  }
  wm <- aggregate_regions(mix, g, by = "region", fun = "weighted_mean",
                          weight = w, min_coverage = 0)
  expect_identical(wm$g[wm$region == "Y"], NA_real_)
  # No base-R warning either: min()/max() used to emit one on an empty group.
  expect_no_warning(aggregate_regions(mix, g, by = "region", fun = "min",
                                      min_coverage = 0))
  expect_no_warning(aggregate_regions(mix, g, by = "region", fun = "max",
                                      min_coverage = 0))
  # Under the default rule the empty group is named, by class.
  expect_warning(aggregate_regions(mix, g, by = "region", fun = "min"),
                 class = "countryatlas_low_coverage")
})

test_that("aggregating groups that do have data is unchanged", {
  skip_slow_on_cran()
  full <- tibble::tibble(iso3c = c("A", "B", "C", "D"),
                         region = c("X", "X", "Y", "Y"),
                         g = c(1, 3, 10, 20), w = c(1, 3, 1, 1))
  val <- function(fn, ...) {
    o <- aggregate_regions(full, g, by = "region", fun = fn, ...)
    o$g[o$region == "X"]
  }
  expect_equal(val("sum"), 4)
  expect_equal(val("mean"), 2)
  expect_equal(val("median"), 2)
  expect_equal(val("min"), 1)
  expect_equal(val("max"), 3)
  expect_equal(val("weighted_mean", weight = w), 2.5)   # (1*1 + 3*3) / 4
  # A partially-missing group still aggregates the values it has.
  part <- tibble::tibble(iso3c = c("A", "B", "C"), region = "X",
                         g = c(2, NA, 4), w = c(1, 1, 1))
  expect_equal(aggregate_regions(part, g, by = "region", fun = "sum")$g, 6)
  expect_equal(aggregate_regions(part, g, by = "region", fun = "mean")$g, 3)
  expect_equal(aggregate_regions(part, g, by = "region",
                                 fun = "weighted_mean", weight = w)$g, 3)
})

test_that("aggregate_regions warns when handed map geometry", {
  skip_slow_on_cran()
  # The polygon backend expands each country into ~400 vertex rows, so a
  # row-wise sum counts it that many times: for the bundled snapshot a regional
  # total of 497,265 became 280,951,373, silently. It cannot de-duplicate on
  # iso3c, because `by = c("region", "year")` roll-ups legitimately repeat a
  # country, so it says what looks wrong instead. Reachable straight off the
  # package's headline call, world_data(geometry = "polygon").
  snap <- countryatlas::world_snapshot$countries
  poly <- suppressWarnings(attach_geometry(snap, geometry = "polygon"))
  expect_warning(aggregate_regions(poly, gdp_per_capita, by = "region"),
                 "map geometry")
  expect_warning(aggregate_regions(poly, gdp_per_capita, by = "region"),
                 class = "countryatlas_warning")
  # Country-level input is silent, and is the answer to trust.
  expect_no_warning(aggregate_regions(snap, gdp_per_capita, by = "region"))
  # A panel with many rows per country is legitimate, and never draws the
  # map-geometry warning: grouped by year it is silent, and grouped by region
  # alone the year joins `by` with a message. (This test once pinned the sum
  # of both years, 10, as silent, then as a warning.)
  panel <- tibble::tibble(iso3c = rep(c("USA", "FRA"), each = 2),
                          year = rep(2000:2001, 2), region = rep("X", 4),
                          g = c(1, 2, 3, 4))
  expect_silent(aggregate_regions(panel, g, by = c("region", "year")))
  expect_no_warning(expect_message(
    out <- aggregate_regions(panel, g, by = "region"),
    class = "countryatlas_by_year"))
  expect_equal(out$g, c(4, 6))
})

test_that("aggregate_regions refuses a weight it would ignore", {
  skip_slow_on_cran()
  # `weight` is read only by fun = "weighted_mean". Any other fun silently
  # returned the *unweighted* figure -- on European GDP per capita that is
  # 38,323 against a population-weighted 29,896, a 22% error with nothing to
  # say so. The mirror-image mistake (weighted_mean with no weight) already
  # aborted; this makes the pair symmetric.
  df <- tibble::tibble(iso3c = c("USA", "CAN", "BRA"),
                       region = c("NA", "NA", "LatAm"),
                       gdp = c(21, 1.7, 1.4), pop = c(330, 38, 213))
  for (f in c("sum", "mean", "median", "min", "max")) {
    expect_error(aggregate_regions(df, gdp, by = "region", fun = f, weight = pop),
                 "only used when", info = f)
    expect_error(aggregate_regions(df, gdp, by = "region", fun = f, weight = pop),
                 class = "countryatlas_error", info = f)
  }
  # Without a weight every fun still works, and weighting really does differ.
  expect_s3_class(aggregate_regions(df, gdp, by = "region", fun = "mean"), "tbl_df")
  unw <- aggregate_regions(df, gdp, by = "region", fun = "mean")
  wtd <- aggregate_regions(df, gdp, by = "region", fun = "weighted_mean", weight = pop)
  expect_false(isTRUE(all.equal(unw$gdp, wtd$gdp)))
})

test_that("share_of_world sums to one within a year", {
  df <- data.frame(iso3c = c("USA", "CHN"), co2 = c(5, 15))
  out <- share_of_world(df, co2)
  expect_equal(out$co2_share, c(0.25, 0.75))
})

test_that("weighted_mean returns NA, not NaN, when the weights sum to zero", {
  skip_slow_on_cran()
  # The unweighted branch goes to some length to turn an empty group into NA --
  # sum() would say 0, mean() NaN, min()/max() -Inf/Inf, each of which reads as
  # a real figure for a region we have no data for. weighted_mean() had the
  # same hole: weighted.mean() divides by the total weight, so all-zero (or
  # cancelling) weights came back NaN.
  g <- function(v, w) {
    d <- tibble::tibble(iso3c = c("A", "B"), region = "R",
                        v = as.numeric(v), w = as.numeric(w))
    aggregate_regions(d, v, "region", fun = "weighted_mean", weight = w,
                      min_coverage = 0)$v[1]
  }
  expect_true(is.na(g(c(10, 20), c(0, 0))))
  expect_false(is.nan(g(c(10, 20), c(0, 0))))
  expect_true(is.na(g(c(10, 20), c(5, -5))))   # cancel to zero
  expect_true(is.na(g(c(NA, NA), c(1, 3))))
  # Unchanged where there is weight to go on.
  expect_equal(g(c(10, 20), c(1, 3)), 17.5)
  expect_equal(g(c(10, NA), c(1, 3)), 10)
})

test_that("per_capita gives NA, not Inf, for an unusable population", {
  skip_slow_on_cran()
  # deflate() and to_ppp() were fixed for this under a test literally called
  # "an unusable deflator or PPP factor gives NA, not Inf", whose comment notes
  # that Inf "propagated silently into every scale and summary downstream".
  # per_capita() is the most used of the family and never got the fix: a zero
  # population produced Inf, in silence.
  d <- function(pop) data.frame(iso3c = paste0("C", seq_along(pop)),
                                year = 2000L, v = seq_along(pop), pop = pop)

  expect_warning(one <- per_capita(d(c(0, 1e4, 1e5)), v, pop),
                 class = "countryatlas_unusable_rows")
  expect_false(any(is.infinite(one$v_per_capita)))
  expect_true(is.na(one$v_per_capita[1]))
  expect_equal(one$v_per_capita[2:3], c(2, 3) / c(1e4, 1e5))
  expect_warning(per_capita(d(c(0, 1e4, 1e5)), v, pop), "1 row has")
  # Zero and missing count as unusable; negative does not.
  expect_warning(per_capita(d(c(0, NA, 1e5)), v, pop), "2 rows have")

  # A *negative* population passes straight through, and silently: that is
  # pinned deliberately by "share_of_world and per_capita pass through odd but
  # valid values" -- negative values are the caller's business and the
  # arithmetic stays honest. Only division by zero is unreportable.
  expect_silent(neg <- per_capita(d(c(-1e3, 1e4, 1e5)), v, pop))
  expect_equal(neg$v_per_capita[1], 1 / -1e3)
  # A missing population has nothing to divide by, so it is NA and says so.
  expect_warning(nap <- per_capita(d(c(NA, 1e4, 1e5)), v, pop),
                 class = "countryatlas_unusable_rows")
  expect_true(is.na(nap$v_per_capita[1]))

  # Nothing usable at all is reported as such.
  expect_warning(none <- per_capita(d(c(0, 0, 0)), v, pop),
                 class = "countryatlas_no_rates")
  expect_true(all(is.na(none$v_per_capita)))

  # Ordinary input is untouched and silent.
  expect_silent(ok <- per_capita(d(c(1e3, 1e4, 1e5)), v, pop))
  expect_equal(ok$v_per_capita, c(1, 2, 3) / c(1e3, 1e4, 1e5))
})

test_that("share_of_world reports a total it cannot use", {
  skip_slow_on_cran()
  mk <- function(v, y = 2000L) {
    data.frame(iso3c = c("FRA", "DEU", "ESP"), year = y, gdp = v)
  }
  # per_capita() and to_ppp() report an unusable denominator; this returned a
  # column of NA in silence, which reads as "no share" rather than "no total".
  expect_warning(share_of_world(mk(c(0, 0, 0)), "gdp"),
                 class = "countryatlas_no_rates")
  expect_warning(share_of_world(mk(c(-5, 0, 5)), "gdp"),
                 class = "countryatlas_no_rates")
  expect_warning(share_of_world(mk(c(1, Inf, 3)), "gdp"),
                 class = "countryatlas_no_rates")
  # A usable total stays silent, and the arithmetic is untouched.
  expect_no_warning(out <- share_of_world(mk(c(1, 2, 3)), "gdp"))
  expect_equal(out$gdp_share, c(1, 2, 3) / 6)

  # On a panel only the unusable years go NA, and the message names them.
  pan <- rbind(mk(c(1, 2, 3), 2000L), mk(c(0, 0, 0), 2001L))
  w <- tryCatch(share_of_world(pan, "gdp"), warning = function(x) x)
  expect_s3_class(w, "countryatlas_unusable_rows")
  msg <- gsub("[[:space:]]+", " ",
              cli::ansi_strip(paste(conditionMessage(w), collapse = " ")))
  expect_match(msg, "1 year", fixed = TRUE)     # agrees at n = 1
  expect_match(msg, "2001", fixed = TRUE)
  expect_match(msg, "3 rows", fixed = TRUE)
  got <- suppressWarnings(share_of_world(pan, "gdp"))
  expect_equal(got$gdp_share[got$year == 2000L], c(1, 2, 3) / 6)
  expect_true(all(is.na(got$gdp_share[got$year == 2001L])))

  # ...and agrees at n = 2 as well.
  pan2 <- rbind(pan, mk(c(0, 0, 0), 2002L))
  w2 <- tryCatch(share_of_world(pan2, "gdp"), warning = function(x) x)
  expect_match(gsub("[[:space:]]+", " ",
                    cli::ansi_strip(paste(conditionMessage(w2), collapse = " "))),
               "2 years", fixed = TRUE)
})

test_that("aggregate_regions handles an sf frame instead of crashing", {
  skip_slow_on_cran()
  # An sf frame carries one row per country, so the totals are right -- but
  # dplyr's sf-aware summarise() unions the geometries per group, and two of
  # the bundled Natural Earth polygons (SDN, MOZ) are invalid, so this died
  # with the raw GEOS error "TopologyException: side location conflict". It also drew
  # the "counts each country once per geometry row" warning, which is true of a
  # polygon frame and false of an sf one.
  skip_if_no_sf_geometry()
  snap <- world_snapshot$countries
  gsf <- suppressWarnings(join_world(snap, geometry = "sf"))

  expect_silent(out <- aggregate_regions(gsf, population, by = "region"))
  expect_s3_class(out, "tbl_df")
  expect_false(inherits(out, "sf"))
  # Identical to dropping the geometry by hand, which is what it now does,
  # with one copy of a country drawn as several features (Cyprus).
  flat <- sf::st_drop_geometry(gsf)
  expect_equal(out, aggregate_regions(flat[!duplicated(flat$iso3c) |
                                             is.na(flat$iso3c), ],
                                      population, by = "region"))
  # By hand without unique(), Cyprus is two rows, and is named as repeated.
  expect_warning(aggregate_regions(sf::st_drop_geometry(gsf), population,
                                   by = "region"),
                 class = "countryatlas_duplicate_rows")
  # A polygon frame still warns: there the vertex hazard is real.
  poly <- suppressWarnings(join_world(snap))
  expect_warning(aggregate_regions(poly, population, by = "region"),
                 "geometry")
  # And a frame that is sf *and* carries long/lat/group must still warn:
  # dropping the geometry leaves the vertex rows behind, so guarding the check
  # as the `else` of the sf branch skipped exactly the frame whose totals are
  # inflated.
  hybrid <- gsf
  hybrid$long <- 0
  hybrid$lat <- 0
  hybrid$group <- seq_len(nrow(gsf))
  expect_warning(aggregate_regions(hybrid, population, by = "region"),
                 "geometry")
})

test_that("per_capita survives an all-NA year column", {
  skip_slow_on_cran()
  # min()/max() of an empty vector gave start = Inf and a bogus WDI request.
  df <- data.frame(iso3c = c("USA", "CHN"), year = NA_integer_,
                   co2 = c(5e6, 1e7), pop = c(331e6, 1402e6))
  out <- per_capita(df, co2, pop)
  expect_true("co2_per_capita" %in% names(out))
  # Without an explicit pop the fetch is mocked, so no network is touched; the
  # point is that `start`/`end` are finite years, not Inf.
  seen <- NULL
  testthat::local_mocked_bindings(
    fetch_wdi = function(indicator, start, end, ...) {
      seen <<- c(start = start, end = end)
      tibble::tibble(iso3c = c("USA", "CHN"), year = NA_integer_,
                     .wdj_pop = c(331e6, 1402e6))
    }
  )
  # The stub returns NA years, so nothing joins and the population is unusable
  # -- which per_capita() now reports rather than handing back a blank column.
  expect_warning(out2 <- per_capita(df[, c("iso3c", "year", "co2")], co2),
                 class = "countryatlas_no_rates")
  expect_true(all(is.finite(seen)))
  expect_true("co2_per_capita" %in% names(out2))
})

test_that("per_capita aborts cleanly on a partial population fetch", {
  skip_slow_on_cran()
  # A fetch missing a join column used to die on a raw vctrs subscript error.
  df <- data.frame(iso3c = c("USA", "CHN"), year = 2020L, co2 = c(5e6, 1e7))
  testthat::local_mocked_bindings(
    fetch_wdi = function(...) {
      tibble::tibble(iso3c = c("USA", "CHN"), .wdj_pop = c(331e6, 1402e6))
    }
  )
  expect_error(per_capita(df, co2), class = "countryatlas_error")
  expect_error(per_capita(df, co2), "Could not fetch population")
})

test_that("no runnable example calls per_capita without an explicit pop", {
  skip_slow_on_cran()
  # That path deliberately errors when the World Bank is unreachable, so it must
  # not appear in an example that R CMD check executes.
  skip_if_not(dir.exists("../../man"), "man/ not present (installed package)")
  offenders <- character()
  for (f in Sys.glob("../../man/*.Rd")) {
    out <- tempfile(fileext = ".R")
    tools::Rd2ex(f, out = out, commentDontrun = TRUE, commentDonttest = FALSE)
    if (!file.exists(out)) next
    src <- paste(readLines(out, warn = FALSE), collapse = "\n")
    calls <- regmatches(src, gregexpr("per_capita\\([^)]*\\)", src))[[1]]
    for (cl in calls) {
      if (length(strsplit(cl, ",")[[1]]) < 3L) offenders <- c(offenders, basename(f))
    }
  }
  expect_length(offenders, 0L)
})

test_that("per_capita() names an infinite population as one", {
  d <- data.frame(iso3c = c("USA", "CHN"), v = c(1, 2), p = c(Inf, 10))
  expect_warning(per_capita(d, v, p), "infinite",
                 class = "countryatlas_unusable_rows")
})

test_that("share_of_world() gives an undated row no share", {
  s <- data.frame(iso3c = c("A", "B", "C", "D"), year = c(2000, 2000, NA, NA),
                  v = c(1, 3, 5, 5))
  expect_silent(out <- share_of_world(s, v))
  expect_equal(out$v_share, c(0.25, 0.75, NA, NA))
})

test_that("aggregate_regions() says how much of each group stands behind it", {
  skip_slow_on_cran()
  # A Sub-Saharan Africa sum without Nigeria came back as 575 with no warning
  # and no coverage column, which reads as the region's total.
  d <- tibble::tibble(iso3c = c("NGA", "ZAF", "KEN", "GHA"),
                      region = "Sub-Saharan Africa",
                      gdp = c(NA, 400, 100, 75), pop = c(223, 60, 55, 34))
  expect_silent(out <- aggregate_regions(d, gdp))
  expect_identical(names(out),
                   c("region", "gdp", "n_countries", "n_reporting", "coverage"))
  expect_equal(out$gdp, 575)
  expect_identical(out$n_countries, 4L)
  expect_identical(out$n_reporting, 3L)
  expect_equal(out$coverage, 0.75)
  # Weighted by population, Nigeria is most of the region: below two-thirds,
  # so the figure is withheld and the group is named.
  expect_warning(w <- aggregate_regions(d, gdp, coverage_weight = pop),
                 class = "countryatlas_low_coverage")
  expect_true(is.na(w$gdp))
  expect_equal(w$coverage_weighted, (60 + 55 + 34) / (223 + 60 + 55 + 34))
  expect_match(conditionMessage(tryCatch(
    aggregate_regions(d, gdp, coverage_weight = pop), warning = identity)),
    "Sub-Saharan Africa", fixed = TRUE)
  # The way back: min_coverage = 0 gives the 3.0.0 number, coverage reported.
  expect_silent(old <- aggregate_regions(d, gdp, coverage_weight = pop,
                                         min_coverage = 0))
  expect_equal(old$gdp, 575)
  # A weighted mean follows the World Bank's weight rule by default.
  expect_warning(wm <- aggregate_regions(d, gdp, fun = "weighted_mean",
                                         weight = pop),
                 class = "countryatlas_low_coverage")
  expect_true(is.na(wm$gdp))
  expect_true("coverage_weighted" %in% names(wm))
})

test_that("aggregate_regions() applies the rule per group and per year", {
  skip_slow_on_cran()
  pan <- tibble::tibble(
    iso3c = rep(c("A", "B", "C"), 2), region = "R", year = rep(2000:2001, each = 3),
    v = c(1, 2, 3, 1, NA, NA))
  expect_warning(out <- aggregate_regions(pan, v, by = c("region", "year")),
                 "R / 2001")
  expect_equal(out$v, c(6, NA))
  expect_equal(out$coverage, c(1, 1 / 3))
  # A country listed twice in a group counts once as a member.
  # (and is named, since its value is added in once per copy).
  rep2 <- tibble::tibble(iso3c = c("A", "A", "B"), region = "R", v = c(1, 1, NA))
  expect_warning(r2 <- aggregate_regions(rep2, v, min_coverage = 0),
                 class = "countryatlas_duplicate_rows")
  expect_identical(r2$n_countries, 2L)
  # Rows with no grouping value are reported, never withheld.
  nk <- tibble::tibble(iso3c = c("A", "B", "C"), region = c("R", NA, NA),
                       v = c(1, 2, NA))
  expect_silent(o <- aggregate_regions(nk, v))
  expect_equal(o$v[is.na(o$region)], 2)
})

test_that("aggregate_regions() validates min_coverage and keeps zero rows typed", {
  skip_slow_on_cran()
  d <- tibble::tibble(iso3c = "A", region = "R", v = 1, w = 1)
  for (bad in list(-0.1, 1.5, NA, "half", c(0.5, 0.6))) {
    expect_error(aggregate_regions(d, v, min_coverage = bad), "min_coverage")
  }
  expect_error(aggregate_regions(d, v, coverage_weight = nope), "nope")
  z <- aggregate_regions(d[0, ], v)
  expect_identical(nrow(z), 0L)
  expect_type(z$coverage, "double")
  expect_type(z$n_countries, "integer")
})

test_that("aggregate_groups() uses the members of each row's year", {
  skip_slow_on_cran()
  pan <- data.frame(iso3c = rep(c("GBR", "FRA", "DEU", "HRV"), each = 2),
                    year = rep(c(2012, 2021), 4), gdp = 1:8)
  expect_silent(out <- aggregate_groups(pan, gdp, "EU", min_coverage = 0))
  # 2012: GBR + FRA + DEU (Croatia joined in 2013); 2021: FRA + DEU + HRV.
  expect_equal(out$gdp, c(1 + 3 + 5, 4 + 6 + 8))
  # Coverage is measured against the whole membership on that date, so the
  # members with no row count as missing: 3 of 27 in both years.
  expect_identical(out$n_countries, c(27L, 27L))
  expect_identical(out$n_reporting, c(3L, 3L))
  expect_warning(low <- aggregate_groups(pan, gdp, "EU"),
                 class = "countryatlas_low_coverage")
  expect_true(all(is.na(low$gdp)))
  # A single as_of applies one membership to every row: the 2012 values of
  # the 2021 members, FRA + DEU + HRV.
  expect_equal(aggregate_groups(pan[pan$year == 2012, ], gdp, "EU",
                                as_of = 2021, min_coverage = 0)$gdp,
               3 + 5 + 7)
})

test_that("aggregate_groups() on a full cross-section is complete", {
  skip_slow_on_cran()
  snap <- countryatlas::world_snapshot$countries
  out <- aggregate_groups(snap, population, c("EU", "G7"))
  expect_identical(out$group, c("EU", "G7"))
  expect_identical(out$n_countries, c(27L, 7L))
  expect_equal(out$coverage, c(1, 1))
  expect_equal(out$population[out$group == "G7"],
               sum(snap$population[snap$iso3c %in% country_groups("G7")$iso3c]))
  wm <- aggregate_groups(snap, gdp_per_capita, "EU", fun = "weighted_mean",
                         weight = population)
  eu <- snap[snap$iso3c %in% country_groups("EU")$iso3c, ]
  expect_equal(wm$gdp_per_capita,
               stats::weighted.mean(eu$gdp_per_capita, eu$population))
})

test_that("aggregate_groups() validates and handles the edges", {
  skip_slow_on_cran()
  snap <- countryatlas::world_snapshot$countries
  expect_error(aggregate_groups(snap, population, "Atlantis"), "Atlantis")
  expect_error(aggregate_groups(snap, population, character()), "groups")
  expect_error(aggregate_groups(snap, population, "EU", fun = "weighted_mean"),
               "weight")
  expect_error(aggregate_groups(snap[, "population"], population, "EU"),
               "iso3c")
  expect_silent(z <- aggregate_groups(snap[0, ], population, "EU"))
  expect_identical(nrow(z), 0L)
  # An undated group warns and uses today's membership.
  pan <- data.frame(iso3c = c("GBR", "IND"), year = 2000, v = 1:2)
  expect_warning(aggregate_groups(pan, v, "Commonwealth", min_coverage = 0),
                 "No dated membership")
})

test_that("per_capita() says when it divides across years", {
  skip_slow_on_cran()
  d <- tibble::tibble(iso3c = c("FRA", "DEU"), gdp = c(3, 20),
                      gdp_year = c(2023L, 2022L), pop = c(5, 9),
                      pop_year = c(2021L, 2022L))
  expect_warning(out <- per_capita(d, gdp, pop),
                 class = "countryatlas_mixed_years")
  expect_match(conditionMessage(tryCatch(per_capita(d, gdp, pop),
                                         warning = identity)),
               "FRA: gdp 2023, pop 2021", fixed = TRUE)
  expect_equal(out$gdp_per_capita, c(3 / 5, 20 / 9))
  # Agreeing years, or no year columns, are silent.
  d$pop_year <- d$gdp_year
  expect_silent(per_capita(d, gdp, pop))
  expect_silent(per_capita(d[, c("iso3c", "gdp", "pop")], gdp, pop))
})

test_that("per_capita() fetches population for the year the value is from", {
  d <- tibble::tibble(iso3c = c("FRA", "DEU"), gdp = c(3, 20),
                      gdp_year = c(2023L, 2022L))
  popf <- tibble::tibble(iso3c = rep(c("FRA", "DEU"), each = 3),
                         year = rep(2021:2023, 2),
                         .wdj_pop = c(100, 200, 300, 1000, 2000, 3000))
  seen <- NULL
  out <- testthat::with_mocked_bindings(
    per_capita(d, gdp),
    fetch_wdi = function(indicator, start, end, ...) {
      seen <<- c(start, end)
      popf
    })
  expect_equal(seen, c(2022, 2023))
  expect_equal(out$gdp_per_capita, c(3 / 300, 20 / 2000))
})

test_that("aggregating a panel without its year aggregates each year", {
  skip_slow_on_cran()
  # aggregate_regions(pan, v) on two countries by two years returned one row,
  # the sum of all four values, with coverage 1 and no condition. The year
  # now joins `by`, with a message, as country_join() adds it to its key.
  pan <- data.frame(iso3c = c("FRA", "FRA", "DEU", "DEU"), region = "Europe",
                    year = c(2000, 2001, 2000, 2001), v = 1:4)
  expect_no_warning(expect_message(out <- aggregate_regions(pan, v),
                                   class = "countryatlas_by_year"))
  expect_identical(names(out), c("region", "year", "v", "n_countries",
                                 "n_reporting", "coverage"))
  expect_equal(out$year, c(2000, 2001))
  expect_equal(out$v, c(4, 6))
  expect_equal(out$coverage, c(1, 1))
  # The message says how to pool the years on purpose.
  msg <- cli::ansi_strip(conditionMessage(tryCatch(aggregate_regions(pan, v),
                                                   message = identity)))
  expect_match(msg, "summarise each country's years first", fixed = TRUE)
  # Naming the year yourself, or a cross-section, is unchanged and silent.
  expect_silent(by_hand <- aggregate_regions(pan, v, by = c("region", "year")))
  expect_identical(out, by_hand)
  expect_silent(cs <- aggregate_regions(pan[pan$year == 2000, ], v))
  expect_identical(names(cs), c("region", "v", "n_countries", "n_reporting",
                                "coverage"))
  expect_equal(cs$v, 4)
  # A year column with one year, or with only missing years besides one, is
  # a cross-section.
  one <- pan[pan$year == 2001, ]
  one$year[1] <- NA
  expect_silent(aggregate_regions(one, v))
  # A summarised panel pools on purpose. Dropping the year instead leaves each
  # country repeated, which is named, though the pooled sum is still computed.
  per_country <- stats::aggregate(v ~ iso3c + region, data = pan, FUN = sum)
  expect_silent(pooled <- aggregate_regions(per_country, v))
  expect_equal(pooled$v, 10)
  expect_warning(dropped <- aggregate_regions(pan[, c("iso3c", "region", "v")], v),
                 class = "countryatlas_duplicate_rows")
  expect_equal(dropped$v, 10)
  # The zero-row leg: no years, no message, typed columns.
  expect_silent(z <- aggregate_regions(pan[0, ], v))
  expect_identical(nrow(z), 0L)
  # aggregate_groups() groups by year itself, but `as_of` applies one
  # membership to every row and the years were added together there too.
  expect_no_warning(aggregate_groups(pan, v, "EU", min_coverage = 0))
  expect_warning(aggregate_groups(pan, v, "EU", as_of = 2010, min_coverage = 0),
                 class = "countryatlas_panel")
})

test_that("a member with no weight makes the weighted coverage unknown", {
  skip_slow_on_cran()
  # Three members, a value for each, a population for one: the weighted mean
  # came back as the one weighted member's value, with coverage 0.33 and
  # coverage_weighted 1, and passed the two-thirds rule without a word.
  d <- data.frame(iso3c = c("FRA", "DEU", "ITA"), region = "R",
                  v = c(10, 20, 30), pop = c(1, NA, NA))
  seen <- list()
  out <- withCallingHandlers(
    aggregate_regions(d, v, fun = "weighted_mean", weight = pop),
    warning = function(w) {
      seen[[length(seen) + 1L]] <<- w
      invokeRestart("muffleWarning")
    })
  cls <- vapply(seen, function(w) class(w)[1L], "")
  expect_identical(cls, c("countryatlas_weight_missing",
                          "countryatlas_low_coverage"))
  msg <- cli::ansi_strip(conditionMessage(seen[[1]]))
  expect_match(msg, "DEU", fixed = TRUE)
  expect_match(msg, "ITA", fixed = TRUE)
  expect_false(grepl("FRA", msg, fixed = TRUE))
  expect_true(is.na(out$v))
  expect_true(is.na(out$coverage_weighted))
  expect_identical(out$n_weighted, 1L)
  expect_equal(out$coverage, 1 / 3)
  # The way back is the same as for any coverage rule.
  expect_warning(old <- aggregate_regions(d, v, fun = "weighted_mean",
                                          weight = pop, min_coverage = 0),
                 class = "countryatlas_weight_missing")
  expect_equal(old$v, 10)
  # Every weight present: the 4.0.0 answer, silently.
  d$pop <- c(1, 2, 3)
  expect_silent(full <- aggregate_regions(d, v, fun = "weighted_mean",
                                          weight = pop))
  expect_equal(full$v, (10 + 40 + 90) / 6)
  expect_equal(full$coverage_weighted, 1)
  expect_identical(full$n_weighted, 3L)
  expect_identical(names(full), c("region", "v", "n_countries", "n_reporting",
                                  "coverage", "n_weighted",
                                  "coverage_weighted"))
  # A coverage weight on a sum, where only the weighted member reports.
  s <- data.frame(iso3c = c("FRA", "DEU", "ITA"), region = "R",
                  v = c(10, NA, NA), pop = c(1, NA, NA))
  expect_warning(expect_warning(
    o <- aggregate_regions(s, v, coverage_weight = pop),
    class = "countryatlas_weight_missing"), class = "countryatlas_low_coverage")
  expect_true(is.na(o$v))
  # An infinite weight is as unknown as a missing one.
  d$pop <- c(1, Inf, 3)
  expect_warning(aggregate_regions(d, v, fun = "weighted_mean", weight = pop,
                                   min_coverage = 0),
                 class = "countryatlas_weight_missing")
  # Rows without a group are not named: they are not a group.
  nk <- data.frame(iso3c = c("FRA", "DEU", "ITA"), region = c("R", "R", NA),
                   v = 1:3, pop = c(1, 2, NA))
  expect_silent(aggregate_regions(nk, v, coverage_weight = pop))
  # The zero-row leg keeps the new column, typed.
  z <- aggregate_regions(d[0, ], v, coverage_weight = pop)
  expect_type(z$n_weighted, "integer")
})

test_that("aggregate_groups() counts an absent member's weight as unknown", {
  skip_slow_on_cran()
  pan <- data.frame(iso3c = rep(c("GBR", "FRA", "DEU", "HRV"), each = 2),
                    year = rep(c(2012, 2021), 4), gdp = 1:8, pop = 1)
  expect_warning(out <- aggregate_groups(pan, gdp, "EU", fun = "weighted_mean",
                                         weight = pop, min_coverage = 0),
                 class = "countryatlas_weight_missing")
  expect_true(all(is.na(out$coverage_weighted)))
  expect_identical(out$n_weighted, c(3L, 3L))
  # 4.0.0 measured the share over the members present, so 3 of 27 members
  # passed as complete weighted coverage.
  expect_warning(expect_warning(
    aggregate_groups(pan, gdp, "EU", fun = "weighted_mean", weight = pop),
    class = "countryatlas_weight_missing"), class = "countryatlas_low_coverage")
})

test_that("an infinite value is counted as missing in an aggregate", {
  skip_slow_on_cran()
  # One Inf for India made South Asia's sum Inf, with coverage 1.
  s2 <- countryatlas::world_snapshot$countries
  s2$gdp_per_capita[s2$iso3c == "IND"] <- Inf
  w <- tryCatch(aggregate_regions(s2, gdp_per_capita), warning = identity)
  expect_s3_class(w, "countryatlas_infinite_value")
  expect_match(cli::ansi_strip(conditionMessage(w)), "IND", fixed = TRUE)
  a <- suppressWarnings(aggregate_regions(s2, gdp_per_capita))
  sa <- a[a$region %in% "South Asia", ]
  expect_true(is.finite(sa$gdp_per_capita))
  expect_identical(sa$n_reporting, sa$n_countries - 1L)
  ok <- countryatlas::world_snapshot$countries
  ref <- aggregate_regions(ok[ok$iso3c != "IND", ], gdp_per_capita)
  expect_equal(sa$gdp_per_capita,
               ref$gdp_per_capita[ref$region %in% "South Asia"])
  # -Inf too, and aggregate_groups() shares the rule.
  pan <- data.frame(iso3c = c("FRA", "DEU"), year = 2021, gdp = c(1, -Inf))
  expect_warning(g <- aggregate_groups(pan, gdp, "EU", min_coverage = 0),
                 class = "countryatlas_infinite_value")
  expect_equal(g$gdp, 1)
  expect_identical(g$n_reporting, 1L)
})
