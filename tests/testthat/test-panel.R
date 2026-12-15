test_that("rank_countries adds rank, percentile, z-score", {
  df <- data.frame(iso3c = c("A", "B", "C"), v = c(3, 1, 2))
  out <- rank_countries(df, v)
  expect_equal(out$rank, c(1, 3, 2))
  expect_true(all(c("percentile", "z_score") %in% names(out)))
})

test_that("complete_years fills a panel by interpolation", {
  df <- data.frame(iso3c = "USA", year = c(2000L, 2002L), gdp = c(1, 3))
  out <- complete_years(df, 2000:2002, method = "linear")
  expect_equal(nrow(out), 3)
  expect_equal(out$gdp[out$year == 2001], 2)
})

test_that("complete_years locf carries forward", {
  df <- data.frame(iso3c = "USA", year = c(2000L, 2002L), gdp = c(1, NA))
  out <- complete_years(df, 2000:2002, method = "locf")
  expect_equal(out$gdp, c(1, 1, 1))
})

test_that("growth_rate computes year-on-year growth", {
  df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(100, 110, 121))
  out <- growth_rate(df, gdp)
  expect_true("gdp_growth" %in% names(out))
  expect_true(is.na(out$gdp_growth[1]))                # first year has no lag
  expect_equal(out$gdp_growth[2], 110 / 100 - 1)       # 0.10
  expect_equal(out$gdp_growth[3], 121 / 110 - 1)       # 0.10
})

test_that("growth_rate computes CAGR from the first non-NA year", {
  df <- data.frame(iso3c = "USA", year = c(2000L, 2002L, 2004L),
                   gdp = c(100, 121, 144))
  out <- growth_rate(df, gdp, type = "cagr")
  expect_true("gdp_growth" %in% names(out))
  # CAGR: (V_t / V_0)^(1/n) - 1
  expect_equal(out$gdp_growth[2], (121 / 100)^(1 / 2) - 1)
  expect_equal(out$gdp_growth[3], (144 / 100)^(1 / 4) - 1)
})

test_that("growth_rate is per-country (groups are isolated)", {
  df <- data.frame(
    iso3c = rep(c("A", "B"), each = 3),
    year  = rep(2000:2002, 2),
    gdp   = c(100, 110, 121, 50, 55, 60)
  )
  out <- growth_rate(df, gdp)
  # Both countries see the same 10 % yoy growth, independent starting points
  expect_equal(out$gdp_growth[out$iso3c == "A"], c(NA, 0.1, 0.1))
  expect_equal(out$gdp_growth[out$iso3c == "B"], c(NA, 0.1, 0.0909090909090909))
})

test_that("growth_rate errors on missing columns", {
  expect_error(growth_rate(data.frame(x = 1), gdp),
               class = "countryatlas_error")
  df <- data.frame(iso3c = "A", year = 2000L)
  expect_error(growth_rate(df, gdp), class = "countryatlas_error")
})

test_that("index_to rebases a series to base year = 100", {
  df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(50, 55, 60))
  out <- index_to(df, gdp, base_year = 2000)
  expect_true("gdp_index" %in% names(out))
  expect_equal(out$gdp_index, c(100, 110, 120))
})

test_that("index_to respects the `to` parameter", {
  df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(50, 55, 60))
  out <- index_to(df, gdp, base_year = 2000, to = 1)
  expect_equal(out$gdp_index, c(1, 1.1, 1.2))
})

test_that("index_to returns NA when base year is missing", {
  df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(50, 55, 60))
  # NA is the documented answer; the verb now also names the countries it
  # could not index, which is what makes an all-NA column readable.
  expect_warning(out <- index_to(df, gdp, base_year = 1999),
                 class = "countryatlas_no_base_year")
  expect_true(all(is.na(out$gdp_index)))
})

test_that("index_to is per-country", {
  df <- data.frame(
    iso3c = rep(c("A", "B"), each = 3),
    year  = rep(2000:2002, 2),
    gdp   = c(100, 150, 200, 10, 12, 14)
  )
  out <- index_to(df, gdp, base_year = 2000)
  expect_equal(out$gdp_index[out$iso3c == "A"], c(100, 150, 200))
  expect_equal(out$gdp_index[out$iso3c == "B"], c(100, 120, 140))
})

test_that("index_to returns NA for zero-valued base", {
  df <- data.frame(iso3c = "A", year = 2000:2002, gdp = c(0, 1, 2))
  # A zero base is unusable, so this country is reported like any other the
  # verb cannot index.
  expect_warning(out <- index_to(df, gdp, base_year = 2000),
                 class = "countryatlas_no_base_year")
  expect_true(all(is.na(out$gdp_index)))
})

# Users pipe out of group_by(), so a grouped frame arrives routinely. Functions
# here impose their own grouping (usually by iso3c) and so are unaffected --
# except rank_countries(), whose mutate() honoured the caller's groups. That
# silently converted the documented global ranking into a within-group one: the
# same data ranked 4,1,3,2 ungrouped and 2,1,2,1 grouped, with `within = NULL`
# in both cases.

test_that("rank_countries ranks globally unless `within` says otherwise", {
  d <- tibble::tibble(iso3c = c("AAA", "BBB", "CCC", "DDD"),
                      region = c("X", "X", "Y", "Y"), g = c(1, 4, 2, 3))
  global <- rank_countries(d, g)$rank
  expect_equal(global, rank_countries(dplyr::group_by(d, region), g)$rank)
  expect_equal(rank_countries(d, g)$percentile,
               rank_countries(dplyr::group_by(d, region), g)$percentile)
  expect_equal(rank_countries(d, g)$z_score,
               rank_countries(dplyr::group_by(d, region), g)$z_score)
  # `within` still works, from either input.
  wi <- rank_countries(d, g, within = region)$rank
  expect_equal(rank_countries(dplyr::group_by(d, region), g, within = region)$rank,
               wi)
  expect_false(identical(global, wi))          # the two really do differ
  # And the global ranking is the right one: rank 1 is the largest value.
  expect_equal(d$g[which(global == 1L)], max(d$g))
})

test_that("an incidental group_by() never changes an answer", {
  skip_slow_on_cran()
  panel <- tibble::tibble(
    iso3c = rep(c("USA", "FRA", "CHN"), each = 4),
    year = rep(2000:2003, 3), region = rep(c("A", "B", "A"), each = 4),
    g = c(1, 2, 3, 4, 10, 11, 12, 13, 100, 110, 120, 130), population = 1e6)
  grp <- dplyr::group_by(panel, region)
  flat <- function(x) dplyr::ungroup(tibble::as_tibble(x))
  expect_equal(flat(growth_rate(grp, g)), flat(growth_rate(panel, g)))
  expect_equal(flat(index_to(grp, g, base_year = 2000)),
               flat(index_to(panel, g, base_year = 2000)))
  expect_equal(flat(lag_by_country(grp, g)), flat(lag_by_country(panel, g)))
  expect_equal(flat(diff_by_country(grp, g)), flat(diff_by_country(panel, g)))
  expect_equal(flat(share_of_world(grp, g)), flat(share_of_world(panel, g)))
  expect_equal(flat(per_capita(grp, g, pop = population)),
               flat(per_capita(panel, g, pop = population)))
  expect_equal(flat(complete_years(grp, value = "g")),
               flat(complete_years(panel, value = "g")))
  expect_equal(flat(aggregate_regions(grp, g, by = c("region", "year"))),
               flat(aggregate_regions(panel, g, by = c("region", "year"))))
  # Pooling the years is warned about (class countryatlas_panel); that is
  # not what this test is about, so the warning is muffled by class.
  pooled <- function(x) {
    withCallingHandlers(rank_countries(x, g), countryatlas_panel = function(w)
      invokeRestart("muffleWarning"))
  }
  expect_equal(flat(pooled(grp)), flat(pooled(panel)))
  # The 3.0.0 verbs postdate this test, and rank_countries()'s comment claims
  # "every other function here likewise imposes its own grouping" -- so check
  # them rather than take the claim.
  expect_equal(flat(interpolate_missing(grp, "g")),
               flat(interpolate_missing(panel, "g")))
  expect_equal(flat(deflate(grp, g, 2000, deflator = population)),
               flat(deflate(panel, g, 2000, deflator = population)))
  expect_equal(flat(to_ppp(grp, g, factor = population)),
               flat(to_ppp(panel, g, factor = population)))
  expect_equal(flat(sigma_convergence(grp, g)), flat(sigma_convergence(panel, g)))
  # These reduce to one row per country, so a 4-year panel earns the
  # countryatlas_panel warning. That is correct and has its own test; here the
  # question is only whether grouping changed the answer.
  suppressWarnings({
    expect_equal(flat(rate_check(grp, g, population)),
                 flat(rate_check(panel, g, population)))
    # smooth_rates() joined these once its pooled prior started reading one row
    # per country rather than every row of the panel.
    expect_equal(flat(smooth_rates(grp, g, population)),
                 flat(smooth_rates(panel, g, population)))
    expect_equal(flat(correlate_indicators(grp)),
                 flat(correlate_indicators(panel)))
    expect_equal(audit_coverage(grp)$na_rates, audit_coverage(panel)$na_rates)
  })

  # The panel branch was safe by accident: share_of_world() regroups by `year`,
  # which replaces the caller's groups. Without a `year` column nothing replaced
  # them, so sum() ran per group and the "share of the world" became a share of
  # the group -- grouped by region the column summed to 2, not 1. Cover that
  # branch explicitly.
  flat_panel <- dplyr::select(dplyr::ungroup(panel), -"year")
  flat_panel <- dplyr::summarise(dplyr::group_by(flat_panel, .data$iso3c),
                                 region = dplyr::first(.data$region),
                                 g = sum(.data$g), .groups = "drop")
  fg <- dplyr::group_by(flat_panel, region)
  expect_warning(shares <- share_of_world(fg, g), "grouping is ignored")
  expect_equal(flat(shares), flat(share_of_world(flat_panel, g)))
  expect_equal(sum(shares$g_share), 1)
})

test_that("no function leaks grouping into its return value", {
  skip_slow_on_cran()
  panel <- tibble::tibble(iso3c = rep(c("USA", "FRA"), each = 3),
                          year = rep(2000:2002, 2), g = c(1, 2, 3, 4, 5, 6),
                          population = 1e6)
  grp <- dplyr::group_by(panel, iso3c)
  for (out in list(growth_rate(grp, g), lag_by_country(grp, g),
                   diff_by_country(grp, g), share_of_world(grp, g),
                   index_to(grp, g, base_year = 2000),
                   rank_countries(grp, g, within = "year"),
                   per_capita(grp, g, pop = population),
                   complete_years(grp, value = "g"))) {
    expect_false(dplyr::is_grouped_df(out))
  }
})

test_that("complete_years(value=) does not fill the columns it was not given", {
  skip_slow_on_cran()
  # `static <- setdiff(names(data), c("year", value))` counted an unlisted
  # numeric column as a static attribute, so it got carry-filled -- naming
  # *fewer* columns in `value` fabricated *more* data, and even method = "none"
  # ("just complete the grid") invented a figure for the missing year.
  pan <- tibble::tibble(iso3c = "USA", year = c(2000, 2001, 2003),
                        v = c(1, 2, 4), w = c(10, 20, 40),
                        name = "United States")
  for (m in c("none", "locf", "linear")) {
    out <- complete_years(pan, value = "v", method = m)
    expect_identical(out$w, c(10, 20, NA, 40), info = m)
    # The genuinely static attribute is still carried into the invented row.
    expect_identical(unique(out$name), "United States", info = m)
  }
  # The requested column is still filled as asked.
  expect_identical(complete_years(pan, value = "v", method = "none")$v,
                   c(1, 2, NA, 4))
  expect_identical(complete_years(pan, value = "v", method = "locf")$v,
                   c(1, 2, 2, 4))
  expect_identical(complete_years(pan, value = "v", method = "linear")$v,
                   c(1, 2, 3, 4))
  # value = NULL treats every measure as a value, and is unchanged by the fix.
  both <- complete_years(pan, method = "locf")
  expect_identical(both$v, c(1, 2, 2, 4))
  expect_identical(both$w, c(10, 20, 20, 40))
})

test_that("growth_rate computes yoy and cagr per country", {
  df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(100, 110, 121))
  g <- growth_rate(df, gdp)
  expect_equal(g$gdp_growth, c(NA, 0.1, 0.1))
  cg <- growth_rate(df, gdp, type = "cagr")
  expect_equal(round(cg$gdp_growth[3], 4), 0.1)
})

test_that("index_to rebases each country to the base year", {
  df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(50, 55, 60))
  out <- index_to(df, gdp, base_year = 2000)
  expect_equal(out$gdp_index, c(100, 110, 120))
})

test_that("lag_by_country and diff_by_country stay within countries", {
  df <- data.frame(
    iso3c = rep(c("A", "B"), each = 3),
    year = rep(2000:2002, 2),
    gdp = c(1, 2, 4, 10, 20, 40)
  )
  lg <- lag_by_country(df, gdp)
  expect_equal(lg$gdp_lag[lg$iso3c == "A"], c(NA, 1, 2))
  expect_equal(lg$gdp_lag[lg$iso3c == "B"], c(NA, 10, 20))  # no cross-country leak

  dd <- diff_by_country(df, gdp)
  expect_equal(dd$gdp_diff[dd$iso3c == "A"], c(NA, 1, 2))

  # n > 1 appends n to the default suffix.
  lg2 <- lag_by_country(df, gdp, n = 2)
  expect_true("gdp_lag2" %in% names(lg2))
  expect_equal(lg2$gdp_lag2[lg2$iso3c == "A"], c(NA, NA, 1))
})

test_that("lag_by_country sorts by year before lagging", {
  df <- data.frame(iso3c = "A", year = c(2002L, 2000L, 2001L), gdp = c(4, 1, 2))
  lg <- lag_by_country(df, gdp)
  expect_equal(lg$gdp_lag[order(lg$year)], c(NA, 1, 2))
  expect_error(lag_by_country(data.frame(x = 1), gdp),
               class = "countryatlas_error")
})

test_that("a repeated country-year is reported before it corrupts a lag", {
  skip_slow_on_cran()
  # Every panel verb here reads neighbouring rows. With France's 2019 present
  # twice (20 and 999), lag_by_country() lagged 2020 against the duplicate
  # rather than the real 2019, and diff_by_country() and growth_rate() turned
  # that into confident nonsense -- a difference of 979 and 4895% growth --
  # with nothing to say the input was malformed.
  dup <- tibble::tibble(iso3c = rep("FRA", 4),
                        year = c(2018L, 2019L, 2019L, 2020L),
                        v = c(10, 20, 999, 30))
  clean <- tibble::tibble(iso3c = rep("FRA", 3), year = 2018:2020,
                          v = c(10, 20, 30))

  expect_warning(growth_rate(dup, v), "repeated country-year")
  expect_warning(index_to(dup, v, base_year = 2018), "repeated country-year")
  expect_warning(lag_by_country(dup, v), "repeated country-year")
  expect_warning(diff_by_country(dup, v), "repeated country-year")
  expect_warning(complete_years(dup, value = "v"), "repeated country-year")
  # It names the offending key.
  expect_warning(lag_by_country(dup, v), "FRA 2019")

  for (f in list(growth_rate, lag_by_country, diff_by_country)) {
    expect_no_warning(f(clean, v))
  }
  expect_no_warning(index_to(clean, v, base_year = 2018))
  expect_no_warning(complete_years(clean, value = "v"))
  # NA keys are not duplicates of one another.
  nas <- tibble::tibble(iso3c = c(NA, NA), year = c(NA_integer_, NA_integer_),
                        v = c(1, 2))
  expect_no_warning(countryatlas:::check_panel_unique(nas))
})

test_that("complete_years names a non-numeric year column", {
  skip_slow_on_cran()
  # The `years` argument is checked carefully; the `year` column was not. A
  # character one reached dplyr's "Can't join `x$year` with `y$year` due to
  # incompatible types" -- naming dplyr's internals, not the column -- and a
  # factor got base R's bare "'min' not meaningful for factors". Both come
  # straight out of a CSV read.
  mk <- function(y) tibble::tibble(iso3c = rep("FRA", 3), year = y,
                                   v = c(10, 20, 30))
  expect_error(complete_years(mk(c("2018", "2019", "2020")), value = "v"),
               '"year" must be numeric')
  expect_error(complete_years(mk(factor(c("2018", "2019", "2020"))),
                              value = "v"), '"year" must be numeric')
  # Both numeric flavours still work.
  expect_equal(nrow(complete_years(mk(2018:2020), value = "v")), 3L)
  expect_equal(nrow(complete_years(mk(c(2018, 2019, 2020)), value = "v")), 3L)
})

test_that("complete_years rejects a missing year", {
  skip_slow_on_cran()
  # The span is inferred with seq(min(year), max(year)), so a single NA gave
  # base R's "'from' must be a finite number" -- naming neither the column nor
  # the package. The `years` argument has been checked for NA all along; the
  # column it defaults from had not, and one blank cell in a CSV is enough.
  mk <- function(y) tibble::tibble(iso3c = rep("FRA", length(y)), year = y,
                                   v = seq_along(y))
  expect_error(complete_years(mk(c(2000L, NA)), value = "v"),
               "must not contain missing values")
  expect_error(complete_years(mk(c(NA_integer_, NA_integer_)), value = "v"),
               "must not contain missing values")
  # The working paths are untouched, including the two that never reach seq().
  expect_equal(nrow(complete_years(mk(c(2000L, 2002L)), value = "v")), 3L)
  expect_equal(nrow(complete_years(mk(integer(0)), value = "v")), 0L)
  expect_equal(nrow(complete_years(mk(c(2000L, 2002L)), years = 2000:2002,
                                   value = "v")), 3L)
})

test_that("rank_countries and share_of_world report a repeated country-year", {
  skip_slow_on_cran()
  # interpolate_missing() and complete_years() already report this shape, but
  # the two verbs that *aggregate across* rows did not -- and their output is
  # the harder to reconcile. On a frame with USA-2020 duplicated,
  # rank_countries() gave the same country ranks 1 and 3, and share_of_world()
  # gave it shares 0.1 and 0.7 against a total that counted it twice.
  dup <- rbind(data.frame(iso3c = c("USA", "FRA"), year = 2020L, v = c(10, 20)),
               data.frame(iso3c = "USA", year = 2020L, v = 70))
  ok <- data.frame(iso3c = c("USA", "FRA"), year = 2020L, v = c(10, 20))

  expect_warning(rank_countries(dup, v), "repeated country-year")
  expect_warning(rank_countries(dup, v), "ranked twice")
  expect_warning(share_of_world(dup, v), "repeated country-year")
  expect_warning(share_of_world(dup, v), "counted twice in the total")
  # The reason is verb-specific: the lag family reads neighbouring rows, these
  # two aggregate across them, and naming the wrong consequence would mislead.
  # Each country here has one year, so the year-keyed lag is also empty, and
  # says so.
  expect_warning(expect_warning(lag_by_country(dup, v), "read neighbouring rows"),
                 "came out NA")

  # Both verbs also accept a *cross-section*, where `year` is absent. Reaching
  # for data$year there warned "Unknown or uninitialised column" and, worse,
  # paste(iso3c, NULL) collapses to iso3c alone -- so two years of one country
  # would have been reported as a repeat, and the bundled snapshot (no year
  # column at all) would have warned on every call.
  xs <- data.frame(iso3c = c("USA", "FRA"), v = c(10, 20))
  expect_silent(rank_countries(xs, v))
  expect_silent(share_of_world(xs, v))
  expect_silent(rank_countries(world_snapshot$countries, gdp_per_capita))
  expect_silent(share_of_world(world_snapshot$countries, population))
  two_years <- data.frame(iso3c = c("USA", "USA"), year = c(2020L, 2021L),
                          v = c(1, 2))
  # Not a repeat. Pooled, the ranks carry the panel warning and nothing else;
  # within each year, nothing at all.
  expect_s3_class(tryCatch(rank_countries(two_years, v), warning = identity),
                  "countryatlas_panel")
  expect_silent(rank_countries(two_years, v, within = year))

  # But a cross-section is keyed on the country alone, so iso3c twice there is
  # a real repeat -- skipping year-less frames outright would have let
  # rank_countries() hand one country two ranks in silence. The noun follows
  # the key.
  xs_dup <- data.frame(iso3c = c("USA", "USA", "FRA"), v = c(1, 999, 5))
  expect_warning(rank_countries(xs_dup, v), "repeated country\\b")
  expect_warning(share_of_world(xs_dup, v), "repeated country\\b")
  xs_dup2 <- data.frame(iso3c = c("USA", "USA", "FRA", "FRA"), v = 1:4)
  expect_warning(rank_countries(xs_dup2, v), "2 repeated countries")

  # A well-formed panel stays silent, and the numbers are unchanged.
  expect_silent(r <- rank_countries(ok, v))
  expect_equal(r$rank, c(2L, 1L))
  expect_silent(s <- share_of_world(ok, v))
  expect_equal(sum(s$v_share), 1)
})

test_that("index_to says base_year is required, as deflate does", {
  skip_slow_on_cran()
  d <- data.frame(iso3c = c("FRA", "FRA"), year = c(2000L, 2001L),
                  gdp = c(100, 110), defl = c(90, 100))
  # It reached check_number() and gave base R's 'argument "base_year" is
  # missing, with no default'.
  expect_error(index_to(d, gdp), "`base_year` is required",
               class = "countryatlas_error")
  expect_error(deflate(d, gdp, deflator = defl), "`base_year` is required")
  # `value` is still reported first when both are missing.
  expect_error(index_to(d), "`value` is required")
  # The numeric-only contract is deliberate and unchanged: index_to() is
  # per-country, so a base year no country has is NA rather than an error, and
  # the message names the value the caller actually supplied.
  expect_error(index_to(d, gdp, base_year = NA), "single finite number")
  err <- tryCatch(index_to(d, gdp, base_year = as.Date("2000-01-01")),
                  error = function(e) e)
  expect_match(cli::ansi_strip(conditionMessage(err)), "2000-01-01",
               fixed = TRUE)
  expect_true(all(is.na(suppressWarnings(
    index_to(d, gdp, base_year = 1999))$gdp_index)))
})

test_that("a panel verb that computes nothing says so", {
  skip_slow_on_cran()
  cs <- data.frame(iso3c = c("FRA", "DEU", "ESP"), year = 2000L,
                   gdp = c(1, 2, 3))
  # One year per country: there is no earlier value, so the derived column is
  # NA throughout and the verb accomplished nothing. It used to say nothing.
  for (call in list(
    function() growth_rate(cs, "gdp"),
    function() growth_rate(cs, "gdp", type = "cagr"),
    function() lag_by_country(cs, "gdp"),
    function() diff_by_country(cs, "gdp"))) {
    expect_warning(call(), class = "countryatlas_all_na_result")
  }
  # The message states what the verb needs, with the count agreeing.
  msg <- function(w) {
    gsub("[[:space:]]+", " ",
         cli::ansi_strip(paste(conditionMessage(w), collapse = " ")))
  }
  expect_match(msg(tryCatch(lag_by_country(cs, "gdp", n = 3),
                            warning = function(w) w)),
               "A lag of 3 needs 4 years", fixed = TRUE)
  expect_match(msg(tryCatch(diff_by_country(cs, "gdp", n = 1),
                            warning = function(w) w)),
               "over 1 year needs", fixed = TRUE)
  expect_match(msg(tryCatch(diff_by_country(cs, "gdp", n = 2),
                            warning = function(w) w)),
               "over 2 years needs", fixed = TRUE)

  # An ordinary panel is silent: only the first year per country is NA.
  pan <- rbind(cs, transform(cs, year = 2001L, gdp = c(2, 3, 4)))
  expect_no_warning(growth_rate(pan, "gdp"))
  expect_no_warning(lag_by_country(pan, "gdp"))
  expect_no_warning(diff_by_country(pan, "gdp"))
  # ...and so is a mixed frame where any country has enough years.
  expect_no_warning(
    lag_by_country(rbind(cs, data.frame(iso3c = "FRA", year = 2001L, gdp = 9)),
                   "gdp"))
  # index_to() keeps its own documented behaviour: NA per country, no notice.
  expect_no_warning(index_to(cs, "gdp", base_year = 2000))
})

test_that("a duplicated column name is named, not left to tibble", {
  skip_slow_on_cran()
  # read.csv(check.names = FALSE) on a sheet with two `gdp` headers. Ten verbs
  # leaked tibble's ".name_repair" message; per_capita() and to_ppp() silently
  # computed from the first and dropped the second.
  mk <- function() {
    d <- data.frame(iso3c = c("FRA", "DEU", "ESP", "ITA"), year = 2000L,
                    gdp = c(1, 2, 3, 4), pop = c(10, 20, 30, 40))
    d$gdp2 <- c(9, 9, 9, 9)
    names(d)[names(d) == "gdp2"] <- "gdp"
    d
  }
  expect_equal(sum(duplicated(names(mk()))), 1L)
  verbs <- list(
    per_capita          = function(x) per_capita(x, "gdp", "pop"),
    share_of_world      = function(x) share_of_world(x, "gdp"),
    index_to            = function(x) index_to(x, "gdp", 2000),
    growth_rate         = function(x) growth_rate(x, "gdp"),
    rank_countries      = function(x) rank_countries(x, "gdp"),
    lag_by_country      = function(x) lag_by_country(x, "gdp"),
    diff_by_country     = function(x) diff_by_country(x, "gdp"),
    to_ppp              = function(x) to_ppp(x, "gdp", "pop"),
    deflate             = function(x) deflate(x, "gdp", 2000, "pop"),
    complete_years      = function(x) complete_years(x, 2000:2001, "gdp"),
    aggregate_regions   = function(x) aggregate_regions(x, "gdp", by = "iso3c"),
    world_table         = function(x) world_table(x, "gdp"),
    audit_coverage      = function(x) audit_coverage(x, "gdp")
  )
  for (nm in names(verbs)) {
    err <- tryCatch(suppressWarnings(suppressMessages(verbs[[nm]](mk()))),
                    error = function(e) e)
    expect_s3_class(err, "countryatlas_error")
    msg <- cli::ansi_strip(paste(conditionMessage(err), collapse = " "))
    expect_match(msg, "gdp", fixed = TRUE, label = paste(nm, "names the column"))
    expect_false(grepl(".name_repair", msg, fixed = TRUE),
                 label = paste(nm, "leaks tibble internals"))
  }
  # interpolate_missing() keeps its own tailored wording.
  expect_error(interpolate_missing(mk(), "gdp"), "duplicated column name")
  # A frame with unique names is untouched.
  ok <- mk()
  names(ok)[5] <- "gdp_alt"
  expect_no_error(per_capita(ok, "gdp", "pop"))
  expect_no_error(rank_countries(ok, "gdp"))
})

test_that("complete_years keeps sf and gives invented years real geometry", {
  skip_slow_on_cran()
  skip_if_no_sf_geometry()
  iso <- c("USA", "FRA", "DEU", "BRA")
  d <- expand.grid(iso3c = iso, year = 2000:2002, stringsAsFactors = FALSE)
  d$gdp <- as.numeric(seq_len(nrow(d)))
  g <- world_geometry(geometry = "sf")
  g <- g[g$iso3c %in% iso, c("iso3c", "geometry")]
  sfp <- sf::st_as_sf(merge(d, g, by = "iso3c"))

  out <- suppressWarnings(complete_years(sfp, 2000:2004, "gdp"))
  # tidyr::complete() drops the class while leaving a live sfc column behind,
  # so the frame looked fine and st_bbox() refused it.
  expect_s3_class(out, "sf")
  expect_silent(sf::st_bbox(out))
  expect_equal(nrow(out), length(iso) * 5L)

  # complete() gives an invented row an *empty* geometry, not NA, so fill()
  # skipped it and the completed years rendered blank.
  expect_equal(sum(sf::st_is_empty(out)), 0L)
  # Each country keeps its own shape rather than borrowing a neighbour's.
  expect_equal(length(unique(sf::st_as_text(sf::st_geometry(out)))), length(iso))
  fr <- out[out$iso3c == "FRA", ]
  expect_equal(length(unique(sf::st_as_text(sf::st_geometry(fr)))), 1L)

  # The values that were already there are untouched.
  m <- merge(sf::st_drop_geometry(out), sf::st_drop_geometry(sfp),
             by = c("iso3c", "year"), suffixes = c("", ".in"))
  expect_equal(m$gdp, m$gdp.in)
  # A non-sf panel still comes back as a plain tibble.
  expect_false(inherits(complete_years(d, 2000:2004, "gdp"), "sf"))
})

test_that("a missing year does not decide an answer by row order", {
  # `year == base_year` is NA for a missing year, and x[c(NA, TRUE)] returns an
  # NA element *before* the real match, so [1] picked up the NA and indexed
  # the whole country to NA. Which happened depended on row order: the same
  # three rows gave 100/150/50 with the missing year last and NA/NA/NA with it
  # first.
  first <- data.frame(iso3c = "USA", year = c(NA, 2000L, 2001L),
                      v = c(10, 20, 30))
  last <- data.frame(iso3c = "USA", year = c(2000L, 2001L, NA),
                     v = c(20, 30, 10))
  expect_equal(index_to(first, v, 2000)$v_index, c(50, 100, 150))
  expect_equal(index_to(last, v, 2000)$v_index, c(100, 150, 50))
  # Both are the same three observations, so both must index off the same base.
  expect_setequal(index_to(first, v, 2000)$v_index,
                  index_to(last, v, 2000)$v_index)
  # A base year that is genuinely absent is still NA, as documented.
  absent <- data.frame(iso3c = "USA", year = c(2001L, 2002L), v = c(20, 30))
  expect_true(all(is.na(suppressWarnings(
    index_to(absent, v, 2000))$v_index)))
})

test_that("an optional column argument is validated like a required one", {
  skip_slow_on_cran()
  # quo_arg_name() says it covers "every unquoted column argument in the
  # package", and for the *required* ones it did. Thirteen optional ones --
  # per_capita(pop), aggregate_regions(weight), rank_countries(within),
  # flow_matrix(weight), flow_map(weight), bubble_map(color),
  # cartogram_map(fill), gridded_cartogram(fill), cartogram_diagnostics(weight),
  # interactive_map(tooltip), animate_world(time), join_world(country_col) --
  # called rlang::as_name() directly, so an expression reached the user as
  # rlang's own "Can't convert a call to a string". In several functions the
  # required argument was checked and the optional one beside it was not:
  # bubble_map() validated `size` but not `color`, flow_map() validated
  # `from`/`to` but not `weight`.
  snap <- world_snapshot$countries
  snap$w <- 1
  d <- data.frame(iso3c = rep(c("USA", "FRA"), each = 3),
                  year = rep(2018:2020, 2), v = c(1, 2, 3, 4, 5, 6),
                  p = c(10, 10, 10, 20, 20, 20), q = c(2, 2, 2, 3, 3, 3),
                  region = "Europe")
  fl <- data.frame(from = "USA", to = "FRA", q = 1)

  expect_error(per_capita(d, v, pop = p * 2), "must name a column")
  expect_error(aggregate_regions(d, v, fun = "weighted_mean", weight = p * 2),
               "must name a column")
  expect_error(rank_countries(d, v, within = q * 2), "must name a column")
  expect_error(flow_matrix(fl, from, to, q * 2), "must name a column")
  expect_error(flow_map(fl, from, to, q * 2), "must name a column")
  expect_error(bubble_map(snap, population, color = w * 2), "must name a column")
  expect_error(gridded_cartogram(snap, population, fill = w * 2),
               "must name a column")
  expect_error(animate_world(d, v, time = year * 2), "must name a column")
  expect_error(join_world(data.frame(nm = "France"), country_col = nm * 2,
                          geometry = "none"), "must name a column")
  # Each names its own argument, not rlang's.
  expect_match(cli::ansi_strip(conditionMessage(tryCatch(
    bubble_map(snap, population, color = w * 2), error = identity))),
    "`color`", fixed = TRUE)

  # An optional column that does not exist was equally unchecked in three of
  # them: per_capita() left pop_vec NULL and failed with base R's "replacement
  # has 0 rows, data has 4".
  expect_error(per_capita(d, v, pop = nosuch), class = "countryatlas_error")
  expect_error(aggregate_regions(d, v, fun = "weighted_mean", weight = nosuch),
               class = "countryatlas_error")
  expect_error(rank_countries(d, v, within = nosuch),
               class = "countryatlas_error")

  # The legitimate forms all still work, including `within`'s deliberate
  # character-vector path -- c("region", "year") is a call, so as_name() cannot
  # read it and the names must be evaluated.
  expect_s3_class(per_capita(d, v, pop = p), "data.frame")
  expect_s3_class(aggregate_regions(d, v, by = c("region", "year"),
                                    fun = "weighted_mean", weight = p),
                  "data.frame")
  expect_s3_class(rank_countries(d, v, within = region), "data.frame")
  expect_s3_class(rank_countries(d, v, within = c("region")), "data.frame")
  expect_s3_class(rank_countries(d, v, within = c("region", "year")),
                  "data.frame")
  # The bundled snapshot has five microstates with no centroid, which
  # bubble_map() reports by design and another test pins.
  expect_s3_class(suppressWarnings(bubble_map(snap, population, color = w)),
                  "ggplot")
  expect_s3_class(join_world(data.frame(nm = "France"), country_col = "nm",
                             geometry = "none"), "data.frame")
})

test_that("growth_rate(type = 'yoy') gives NA, not Inf, after a zero", {
  d <- data.frame(iso3c = "USA", year = 2000:2003, v = c(0, 5, 0, 0))
  expect_warning(g <- growth_rate(d, v), class = "countryatlas_zero_base")
  # 5 after 0 was Inf and 0 after 0 NaN; 0 after 5 is a real -100%.
  expect_equal(g$v_growth, c(NA, NA, -1, NA))
  expect_false(any(is.infinite(g$v_growth) | is.nan(g$v_growth)))
  # An ordinary series is untouched and silent.
  ok <- data.frame(iso3c = "USA", year = 2000:2002, v = c(100, 110, 121))
  expect_silent(g2 <- growth_rate(ok, v))
  expect_equal(g2$v_growth, c(NA, 0.1, 0.1))
})

test_that("a row with no year gets no lag, difference or growth", {
  d <- data.frame(iso3c = "A", year = c(2000, NA, 2001), v = c(1, 5, 2))
  for (f in list(growth_rate, lag_by_country, diff_by_country)) {
    out <- suppressWarnings(f(d, v))
    new <- setdiff(names(out), names(d))
    expect_true(is.na(out[[new]][is.na(out$year)]))
    # The dated rows are exactly what they are without the stray row.
    clean <- suppressWarnings(f(d[!is.na(d$year), ], v))
    expect_equal(out[[new]][!is.na(out$year)], clean[[new]])
  }
})

test_that("complete_years() carries forward in time order", {
  # 1999 is in the data but not in `years`. complete() appended it after the
  # grid, so locf carried nothing into 2000 and the rows came back unsorted.
  d <- data.frame(iso3c = "USA", year = c(1999, 2001), gdp = c(1, 3))
  out <- complete_years(d, years = 2000:2002, method = "locf")
  expect_equal(out$year, 1999:2002)
  expect_equal(out$gdp, c(1, 1, 3, 3))
})

test_that("base-year warnings count unidentified countries separately", {
  skip_slow_on_cran()
  d <- data.frame(iso3c = c(NA, NA, "USA", "USA"),
                  country = c("Freedonia", "Sylvania", "USA", "USA"),
                  year = c(2000, 2000, 2000, 2001), v = c(1, 2, 3, 6),
                  defl = c(1, 1, 1, 1))
  # Two unidentified rows are two countries, named by what identifies them,
  # not "1 country: NA".
  w <- tryCatch(index_to(d, v, base_year = 2001),
                countryatlas_no_base_year = function(w) conditionMessage(w))
  w <- gsub("\\s+", " ", w)
  expect_match(w, "2 countries")
  expect_match(w, "Freedonia")
  expect_match(w, "Sylvania")
  w2 <- tryCatch(deflate(d, v, base_year = 2001, deflator = defl),
                 warning = function(w) conditionMessage(w))
  expect_match(w2, "2 countries")
  expect_match(w2, "Freedonia")
})

test_that("growth_rate() does not read the row after an infinity as -100%", {
  skip_slow_on_cran()
  d <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(100, Inf, 121))
  expect_warning(g <- growth_rate(d, gdp), class = "countryatlas_infinite_base")
  expect_equal(g$gdp_growth, c(NA, Inf, NA))
  base <- data.frame(iso3c = rep(c("USA", "FRA"), each = 3),
                     year = rep(2000:2002, 2),
                     gdp = c(Inf, 110, 121, 100, 110, 121))
  expect_warning(cg <- growth_rate(base, gdp, type = "cagr"), "USA")
  expect_true(all(is.na(cg$gdp_growth[cg$iso3c == "USA"])))
  expect_equal(cg$gdp_growth[cg$iso3c == "FRA"], c(NA, 0.1, 0.1))
})

test_that("growth_rate(type = 'cagr') names a country with a zero base", {
  d <- tibble::tibble(iso3c = rep(c("FRA", "ITA"), each = 3),
                      year = rep(2015:2017, 2), v = c(0, 2, 3, 1, 2, 4))
  # FRA came back NA throughout with nothing said: a negative base is reported
  # with the negative rows, an infinite one on its own, a zero one not at all.
  expect_warning(out <- growth_rate(d, v, type = "cagr"),
                 class = "countryatlas_zero_base")
  expect_true(all(is.na(out$v_growth[out$iso3c == "FRA"])))
  expect_equal(out$v_growth[out$iso3c == "ITA" & out$year == 2017], 1)
  # With every base zero it was blamed on the series being too short.
  w <- testthat::capture_warnings(
    growth_rate(d[d$iso3c == "FRA", ], v, type = "cagr"))
  expect_length(w, 1L)
  expect_match(w, "zero")
})

test_that("index_to validates its column and its scalars", {
  skip_slow_on_cran()
  df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(50, 55, 60))
  # Used to fail with a dplyr error from inside mutate().
  expect_error(index_to(df, not_a_column, base_year = 2000), "not found in")
  expect_error(index_to(df, gdp, base_year = NA), "single finite number")
  expect_error(index_to(df, gdp, base_year = 2000, to = NA),
               "single finite number")
  expect_error(index_to(data.frame(x = 1), gdp, base_year = 2000),
               class = "countryatlas_error")
  out <- index_to(df, gdp, base_year = 2000)
  expect_equal(out$gdp_index, c(100, 110, 120))
  # A base year with no observation gives NA rather than a wrong index -- and
  # now names the country it could not index, so the all-NA column is readable.
  expect_warning(none <- index_to(df, gdp, base_year = 1999),
                 class = "countryatlas_no_base_year")
  expect_true(all(is.na(none$gdp_index)))
})

test_that("rank_countries() warns when it pools the years of a panel", {
  # Three countries by two years: France 2020 ranked 1 and France 2000 ranked
  # 6, with z_score computed across all six country-years, and no warning.
  pan <- data.frame(iso3c = rep(c("FRA", "DEU", "ITA"), each = 2),
                    year = rep(c(2000, 2020), 3),
                    gdp = c(10, 40, 20, 30, 15, 16))
  expect_warning(pooled <- rank_countries(pan, gdp),
                 class = "countryatlas_panel")
  expect_identical(sort(pooled$rank), 1:6)
  expect_silent(by_year <- rank_countries(pan, gdp, within = year))
  expect_identical(by_year$rank[by_year$year == 2020], c(1L, 2L, 3L))
  # One year, or no year column, is a cross-section and stays silent.
  expect_silent(rank_countries(pan[pan$year == 2000, ], gdp))
  expect_silent(rank_countries(pan[pan$year == 2000, c("iso3c", "gdp")], gdp))
})

test_that("lags, differences and yoy growth are keyed on the year", {
  skip_slow_on_cran()
  # 3.0.0 compared each row with the previous one and warned about gaps; a
  # gapped panel's "one-year" change silently spanned two years. Year-keyed,
  # the change that has no year one earlier is NA.
  d <- data.frame(iso3c = "FRA", year = c(2000, 2002, 2003, 2005),
                  v = c(100, 110, 121, 133))
  expect_no_warning(l <- lag_by_country(d, v))
  expect_equal(l$v_lag, c(NA, NA, 110, NA))
  expect_equal(diff_by_country(d, v, n = 2)$v_diff2, c(NA, 10, NA, 12))
  expect_equal(growth_rate(d, v)$v_growth, c(NA, NA, 0.1, NA))
  # The 3.0.0 behaviour, by name, still warns about the gaps.
  expect_warning(r <- lag_by_country(d, v, by = "row"),
                 class = "countryatlas_irregular_years")
  expect_equal(r$v_lag, c(NA, 100, 110, 121))
  expect_warning(growth_rate(d, v, by = "row"),
                 class = "countryatlas_irregular_years")
  # Never across countries.
  two <- data.frame(iso3c = c("FRA", "DEU"), year = c(2000, 2001), v = 1:2)
  expect_warning(l2 <- lag_by_country(two, v), "came out NA")
  expect_true(all(is.na(l2$v_lag)))
  # A factor or Date year is read as a year; labels that are not years need
  # by = "row".
  f <- transform(d, year = factor(year))
  expect_equal(lag_by_country(f, v)$v_lag, c(NA, NA, 110, NA))
  dt <- transform(d, year = as.Date(paste0(year, "-01-01")))
  expect_equal(lag_by_country(dt, v)$v_lag, c(NA, NA, 110, NA))
  e <- data.frame(iso3c = "FRA", year = c("pre-war", "post-war"), v = 1:2)
  expect_error(lag_by_country(e, v), class = "countryatlas_year_not_numeric")
  expect_no_error(lag_by_country(e, v, by = "row"))
})
