# Aggregates and per-capita values ---------------------------------------------

#' Normalise an indicator by population
#'
#' Removes the "is this map just a population map?" footgun by dividing a value
#' column by population. If no population column is supplied, `SP.POP.TOTL` is
#' pulled automatically for the relevant countries and years.
#'
#' @param data A country-level (or panel) data frame with `iso3c`.
#' @param value The value column to normalise (unquoted).
#' @param pop Optional population column (unquoted). If absent, population is
#'   fetched from WDI.
#' @param suffix Suffix for the new column (default `"_per_capita"`).
#' @param cache Whether to use the WDI cache when fetching population.
#'
#' @return `data` with a new per-capita column.
#' @export
#' @examples
#' df <- data.frame(iso3c = c("USA", "CHN"), year = 2020L,
#'                  co2 = c(5e6, 1e7), pop = c(331e6, 1402e6))
#' per_capita(df, co2, pop)
per_capita <- function(data, value, pop = NULL, suffix = "_per_capita",
                       cache = TRUE) {
  check_bool(cache, "cache")
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  if (!val_name %in% names(data)) {
    wdj_abort("Column {.val {val_name}} not found in {.arg data}.")
  }
  check_numeric_col(data, val_name)
  pop_q <- rlang::enquo(pop)
  if (!rlang::quo_is_null(pop_q)) {
    # quo_arg_name(), not as_name(): `value` above is validated and `pop` was
    # not, so per_capita(d, v, pop = p * 2) reached the user as rlang's own
    # "Can't convert a call to a string" -- naming neither the argument nor
    # what it wanted. Nor was the column's existence checked, so a typo left
    # pop_vec NULL and the division failed with base R's "replacement has 0
    # rows, data has 4".
    pop_name <- quo_arg_name(pop_q, "pop")
    check_cols(data, pop_name)
    check_numeric_col(data, pop_name)
    warn_mixed_years(data, val_name, pop_name, what = "divide")
    pop_vec <- data[[pop_name]]
  } else {
    if (!"iso3c" %in% names(data)) {
      wdj_abort("{.arg data} needs an {.field iso3c} column to fetch population.")
    }
    # The fetched population is joined on `year`, and a character year (what
    # read.csv() gives for "2020") made dplyr refuse with "Can't join
    # `x$year` with `y$year` due to incompatible types", after the download.
    # deflate() carries this guard for the same join; checked before fetching.
    # The population is fetched for the year the value comes from: the
    # value's own `<value>_year` when country_data(latest = TRUE) recorded
    # one, otherwise the frame's `year`. Joining a latest-value frame on
    # `year` alone was impossible (it has none), so it fell back to last
    # year's population whatever year the value was from.
    yr_col <- c(paste0(val_name, "_year"), "year")
    yr_col <- yr_col[yr_col %in% names(data)][1]
    if (!is.na(yr_col)) check_numeric_col(data, yr_col)
    years <- if (!is.na(yr_col)) unique(stats::na.omit(data[[yr_col]])) else NULL
    # An all-NA (or absent) year column leaves nothing to bound the fetch with;
    # min()/max() would return Inf/-Inf and the World Bank request would be
    # nonsense. Fall back to last year, as for a frame with no year at all.
    if (!length(years)) years <- as.integer(format(Sys.Date(), "%Y")) - 1L
    popdf <- fetch_wdi(c(.wdj_pop = "SP.POP.TOTL"),
                       start = min(years), end = max(years), cache = cache)
    # A failed or empty World Bank fetch comes back as a keys-only tibble
    # (fetch_wdi() degrades rather than erroring), so say so instead of
    # dying on a "column `.wdj_pop` doesn't exist" subscript error. Check every
    # column the join below needs, `year` included, so a partial result can't
    # crash with a raw vctrs subscript error either.
    need <- c("iso3c", if (!is.na(yr_col)) "year", ".wdj_pop")
    if (!all(need %in% names(popdf)) || !nrow(popdf)) {
      wdj_abort(c(
        "Could not fetch population ({.val SP.POP.TOTL}) from the World Bank.",
        "i" = "Pass a population column with {.arg pop} to compute per-capita values offline."
      ))
    }
    # A caller's own `.wdj_pop` column would collide in the join below: dplyr
    # would suffix both sides to `.wdj_pop.x`/`.wdj_pop.y`, leaving
    # `data[[".wdj_pop"]]` NULL, and the division then failed with base R's
    # "replacement has 0 rows, data has 2". Drop it -- the fetched population is
    # what this branch is for, and the column is removed again below either way.
    data[[".wdj_pop"]] <- NULL
    if (!is.na(yr_col)) {
      data <- dplyr::left_join(data, one_per_key(popdf[, c("iso3c", "year", ".wdj_pop")]),
                               by = c("iso3c", stats::setNames("year", yr_col)),
                               na_matches = "never",
                               relationship = "many-to-one")
    } else {
      popdf <- dplyr::distinct(popdf, .data$iso3c, .keep_all = TRUE)
      data <- dplyr::left_join(data, popdf[, c("iso3c", ".wdj_pop")], by = "iso3c",
                               na_matches = "never", relationship = "many-to-one")
    }
    pop_vec <- data[[".wdj_pop"]]
    data[[".wdj_pop"]] <- NULL
  }

  check_string(suffix, "suffix")
  new_col <- paste0(val_name, suffix)
  warn_overwrite(data, new_col)
  # A zero population gave Inf -- exactly what deflate() and to_ppp() were
  # already fixed for, under a test called "an unusable deflator or PPP factor
  # gives NA, not Inf" whose comment notes that Inf "propagated silently into
  # every scale and summary downstream". per_capita() is the most used of the
  # family and never got the fix.
  #
  # Zero and non-finite only: a *negative* population passes through, because
  # "share_of_world and per_capita pass through odd but valid values" pins that
  # deliberately -- "negative values are the caller's business; the arithmetic
  # stays honest". Division by zero is the only part we cannot report.
  usable <- is.finite(pop_vec) & pop_vec != 0
  pop_label <- if (!rlang::quo_is_null(pop_q)) pop_name else "population"
  # length() first: !any(logical(0)) is TRUE, so a zero-row frame was told
  # it had nothing usable rather than simply having nothing.
  if (length(usable) && !any(usable)) {
    wdj_warn(c(
      "No usable {.field {pop_label}}, so nothing could be put per capita.",
      "i" = "A denominator must be finite and non-zero; {.field {new_col}} is
             {.val {NA}} throughout."
    ), class = "countryatlas_no_rates")
  } else if (any(!usable)) {
    # "zero, missing or infinite": `usable` is is.finite() & != 0, so an
    # infinite population lands here too, and a message naming only the other
    # two sent the reader looking for a zero or a gap that was not there.
    wdj_warn(c(
      "{sum(!usable)} row{?s} ha{?s/ve} a zero, missing or infinite
       {.field {pop_label}}, so {.field {new_col}} is {.val {NA}} there.",
      "i" = "A zero population would divide to {.val {Inf}}; a missing one has
             nothing to divide by. Negative populations pass through."
    ), class = "countryatlas_unusable_rows")
  }
  data[[new_col]] <- num_ifelse(usable, data[[val_name]] / pop_vec)
  wdj_return_frame(data)
}

#' Roll countries up to region / income / continent
#'
#' Aggregate a country-level value to a coarser grouping, optionally with
#' population-weighted means.
#'
#' @param data A country-level data frame.
#' @param value The value column to aggregate (unquoted).
#' @param by Grouping column(s) (character), default `"region"`. Combine with
#'   `"year"` for panel roll-ups.
#' @param fun Aggregation: `"sum"` (default), `"mean"`, `"median"`, `"min"`,
#'   `"max"` or `"weighted_mean"`.
#' @param weight Optional weight column (unquoted) for `"weighted_mean"`.
#' @param min_coverage The smallest share of a group that has to report before
#'   an aggregate is computed, between 0 and 1. Default `2/3`, the World Bank's
#'   rule for its own regional aggregates. Below it the group's value is `NA`,
#'   with a warning naming the group. `0` computes every group from whatever it
#'   has, as 3.0.0 did.
#' @param coverage_weight Optional column (unquoted), typically population,
#'   whose share among the reporting members measures coverage instead of the
#'   count of countries. For `fun = "weighted_mean"` it defaults to `weight`.
#'
#' @section Coverage:
#' A sum over a region that is missing its largest member is not that region's
#' total, and nothing about the number says so. So every row reports how much
#' of the group stands behind it: `n_countries` (members present in `data`),
#' `n_reporting` (members with a value), `coverage` (their share) and, with a
#' coverage weight, `coverage_weighted` (the share of that weight the reporting
#' members hold). A group whose coverage is below `min_coverage` is `NA`.
#'
#' The default threshold is the World Bank's rule for the aggregates in the
#' World Development Indicators: a sum is not computed when more than a third
#' of the observations are missing, and a weighted mean is not computed when
#' missing data account for more than a third of the weights. Coverage is
#' tested on `coverage_weighted` when there is one, so `fun = "weighted_mean"`
#' follows the second rule by default. Note that only members present in `data`
#' are counted: a country with no row at all is invisible to this check, so
#' complete the frame against the full membership first (for example with
#' [country_codes()] or [country_groups()]) when that matters. Rows whose
#' grouping value is missing are reported but never withheld: they are not a
#' group with a membership to fall short of.
#'
#' @section Groups with no data:
#' Missing values are dropped before aggregating, so a group is summarised from
#' whatever it does have. A group with *no* non-missing value returns `NA`
#' rather than a figure: `sum()` would otherwise report `0`, `mean()` `NaN` and
#' `min()`/`max()` `-Inf`/`Inf`, each of which reads as a real total for a
#' region we simply have no data for. Use [audit_coverage()] to see where those
#' gaps are.
#'
#' @return A tibble of `by`, the aggregated value, `n_countries`,
#'   `n_reporting` and `coverage`, plus `coverage_weighted` when a coverage
#'   weight applies.
#' @seealso [aggregate_groups()] to aggregate by dated group membership.
#' @export
#' @examples
#' df <- data.frame(iso3c = c("USA", "CAN", "BRA"),
#'                  region = c("North America", "North America", "Latin America"),
#'                  gdp = c(21, 1.7, 1.4))
#' aggregate_regions(df, gdp, fun = "sum")
#'
#' # A region missing a third of its members is not aggregated by default.
#' ssa <- data.frame(iso3c = c("NGA", "ZAF", "KEN"), region = "Sub-Saharan Africa",
#'                   gdp = c(NA, 400, 100), pop = c(223, 60, 55))
#' aggregate_regions(ssa, gdp, coverage_weight = pop, min_coverage = 0)
aggregate_regions <- function(data, value, by = "region", fun = "sum",
                              weight = NULL, min_coverage = 2/3,
                              coverage_weight = NULL) {
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  fun <- rlang::arg_match(fun, c("sum", "mean", "median", "min", "max", "weighted_mean"))
  check_number(min_coverage, "min_coverage", lo = 0, hi = 1)
  # `by` takes strings, and `value` right above it takes a bare column, so
  # writing `by = region` is the natural slip. It failed while `by` was being
  # evaluated -- base R's "object 'region' not found", which names neither the
  # argument nor the package -- before the check just below could run. Three
  # other character column arguments already caught this.
  by_expr <- substitute(by)
  by <- tryCatch(force(by), error = function(e) {
    abort_bare_column(by_expr, "by", e)
  })
  if (!is.character(by) || !length(by) || anyNA(by)) {
    wdj_abort(c("{.arg by} must name at least one grouping column.",
                "x" = if (!length(by)) "Got 0 values." else "Got {.val {by}}."))
  }
  check_cols(data, val_name)
  check_numeric_col(data, val_name)
  # A geometry-joined frame has one row per polygon vertex, so summing it counts
  # each country once per vertex -- for the bundled snapshot that turned a
  # regional total of 497,265 into 280,951,373, silently. We cannot just
  # de-duplicate on iso3c, because `by = c("region", "year")` panel roll-ups
  # legitimately have many rows per country, so say what looks wrong instead.
  # An sf frame is the one geometry shape this does not apply to: it carries one
  # row per country, so the totals are right and the warning below would
  # misinform. What it did instead was crash -- dplyr's sf-aware summarise()
  # unions the geometries per group, and the bundled Natural Earth polygons
  # include two invalid ones (SDN and MOZ), so aggregate_regions(sf_frame) died
  # with the raw GEOS error "TopologyException: side location conflict". The documented
  # return is "a tibble of `by` plus the aggregated value", so the geometry is
  # not wanted here at all: drop it, as smooth_rates(), morans_i() and
  # world_table() already do.
  if (is_sf(data)) {
    data <- sf_drop(data)
  }
  # Checked after the drop, not as its `else`: a frame can be sf *and* carry
  # long/lat/group columns, and dropping the geometry leaves the vertex rows
  # behind. Guarding with `else if` skipped the warning for exactly that frame
  # -- the one case where the totals really are inflated.
  if (has_map_geometry(data)) {
    wdj_warn(c(
      "{.arg data} looks like it has map geometry attached.",
      "!" = "Aggregating it counts each country once per geometry row.",
      "i" = "Aggregate the country-level table first, then attach geometry."
    ))
  }
  missing_by <- setdiff(by, names(data))
  if (length(missing_by)) {
    wdj_abort("Grouping column{?s} {.val {missing_by}} not found in {.arg data}.")
  }
  w_q <- rlang::enquo(weight)
  has_w <- !rlang::quo_is_null(w_q)
  if (fun == "weighted_mean" && !has_w) {
    wdj_abort('{.arg weight} is required when {.code fun = "weighted_mean"}.')
  }
  # The mirror image was silent: `weight` is read only by "weighted_mean", so
  # fun = "mean" with a weight returned the *unweighted* mean -- the wrong
  # number, with nothing to say so.
  if (has_w && fun != "weighted_mean") {
    wdj_abort(c(
      '{.arg weight} is only used when {.code fun = "weighted_mean"}.',
      "x" = 'Got {.code fun = "{fun}"}, which ignores it.',
      "i" = 'Pass {.code fun = "weighted_mean"} to weight, or drop {.arg weight}.'
    ))
  }

  if (fun == "weighted_mean") {
    w_name <- quo_arg_name(w_q, "weight")
    check_cols(data, w_name)
    check_numeric_col(data, w_name)
  }
  cw_q <- rlang::enquo(coverage_weight)
  cw_name <- if (!rlang::quo_is_null(cw_q)) {
    quo_arg_name(cw_q, "coverage_weight")
  } else if (fun == "weighted_mean") w_name
  if (!is.null(cw_name)) {
    check_cols(data, cw_name)
    check_numeric_col(data, cw_name)
  }
  # A panel aggregated by region alone adds its years together: two countries
  # by two years came back as one row holding the sum of all four values, with
  # coverage 1. aggregate_groups() groups by year itself; this verb has to be
  # told, so say so.
  if ("year" %in% names(data) && !"year" %in% by) {
    yrs <- unique(stats::na.omit(data$year))
    if (length(yrs) > 1L) {
      wdj_warn(c(
        "{.arg data} spans {length(yrs)} years, and {.arg by} does not include
         {.field year}, so each group adds its years together.",
        "i" = "Add {.val year} to {.arg by} to aggregate each year, as in
               {.code by = c(\"{by[1]}\", \"year\")}, or summarise the years
               first."
      ), class = "countryatlas_panel")
    }
  }
  aggregate_core(data, val_name, by, fun,
                 w_name = if (fun == "weighted_mean") w_name, cw_name = cw_name,
                 min_coverage = min_coverage)
}

# The arithmetic behind aggregate_regions() and aggregate_groups(): the value
# per group plus how much of the group stands behind it. Arguments arrive
# validated; `call` is the verb a coverage warning should name.
aggregate_core <- function(data, val_name, by, fun, w_name = NULL,
                           cw_name = NULL, min_coverage = 2/3,
                           call = rlang::caller_env()) {
  # Whether a member reports: it has a value, and for a weighted mean a
  # weight too, since without one it contributes nothing to the mean.
  reports <- !is.na(data[[val_name]])
  if (fun == "weighted_mean") reports <- reports & !is.na(data[[w_name]])
  data[[".wdj_reports"]] <- reports
  # Members are countries where there is a code, so a country listed twice in
  # a group counts once; an uncoded row stands for itself.
  data[[".wdj_unit"]] <- if ("iso3c" %in% names(data)) {
    ifelse(blank_key(data$iso3c), paste0(".row", seq_len(nrow(data))),
           as.character(data$iso3c))
  } else as.character(seq_len(nrow(data)))
  grouped <- dplyr::group_by(data, dplyr::across(dplyr::all_of(by)))
  cov <- dplyr::summarise(
    grouped,
    n_countries = dplyr::n_distinct(.data$.wdj_unit),
    n_reporting = dplyr::n_distinct(.data$.wdj_unit[.data$.wdj_reports]),
    coverage_weighted = if (is.null(cw_name)) NA_real_ else {
      w <- .data[[cw_name]]
      tot <- sum(w[is.finite(w)])
      if (!is.finite(tot) || tot <= 0) NA_real_ else
        sum(w[is.finite(w) & .data$.wdj_reports]) / tot
    },
    .groups = "drop"
  )
  out <- if (fun == "weighted_mean") {
    dplyr::summarise(
      grouped,
      "{val_name}" := {
        ok <- !is.na(.data[[val_name]]) & !is.na(.data[[w_name]])
        wsum <- sum(.data[[w_name]][ok])
        # weighted.mean() divides by the total weight, so a group whose weights
        # are all zero (or cancel out) came back NaN -- the very failure the
        # unweighted branch below goes to some length to avoid, and which the
        # documented promise of NA for an ungroundable group rules out. No
        # weight anywhere is the same absence as no data.
        if (!any(ok) || !is.finite(wsum) || wsum == 0) NA_real_ else
          stats::weighted.mean(.data[[val_name]][ok], .data[[w_name]][ok])
      },
      .groups = "drop"
    )
  } else {
    # A group with no non-NA values has nothing to aggregate, and every base
    # function gets that wrong differently: sum() returns 0, mean() NaN, and
    # min()/max() -Inf/Inf with a warning. All three read as a real figure --
    # "this region's total is 0" is a claim, not an absence. NA is the honest
    # answer, and min/max already returned it; do the same for every `fun`.
    empty_is_na <- function(f) {
      function(v, na.rm = TRUE) {
        u <- if (isTRUE(na.rm)) v[!is.na(v)] else v
        if (!length(u)) return(NA_real_)
        f(u)
      }
    }
    f <- empty_is_na(switch(fun, sum = sum, mean = mean, median = stats::median,
                            min = min, max = max))
    dplyr::summarise(
      grouped,
      "{val_name}" := f(.data[[val_name]], na.rm = TRUE),
      .groups = "drop"
    )
  }
  # A Sub-Saharan Africa sum without Nigeria came back as a regional total,
  # with nothing to say a quarter of the region was missing. Report how much
  # stands behind every row, and withhold the rows that fall below the rule.
  out$n_countries <- cov$n_countries
  out$n_reporting <- cov$n_reporting
  out$coverage <- num_ifelse(cov$n_countries > 0,
                             cov$n_reporting / cov$n_countries)
  if (!is.null(cw_name)) out$coverage_weighted <- cov$coverage_weighted
  apply_min_coverage(out, val_name, by, min_coverage,
                     test = if (is.null(cw_name)) out$coverage else
                       dplyr::coalesce(cov$coverage_weighted, out$coverage),
                     call = call)
}

# Withhold the aggregates whose coverage falls below the threshold, and name
# the groups. A group with nothing reporting is NA whatever the rule, and is
# named too when the rule is in force, since it is below any positive one.
#
# The rows whose grouping value is missing are not a group with a membership
# to fall short of: on a map-ready frame they are the basemap countries the
# data never covered. The rule leaves them as they are.
apply_min_coverage <- function(out, val_name, by, min_coverage, test,
                               call = rlang::caller_env()) {
  unkeyed <- Reduce(`|`, lapply(out[by], is.na), logical(nrow(out)))
  low <- !is.na(test) & test < min_coverage & !unkeyed
  if (!any(low)) return(out)
  out[[val_name]][low] <- NA
  lab <- do.call(paste, c(unname(lapply(out[low, by, drop = FALSE], as.character)),
                          sep = " / "))
  pct <- sprintf("%s (%s%%)", lab, fmt_num(round(100 * test[low])))
  wdj_warn(c(
    "{sum(low)} group{?s} {?falls/fall} below the {fmt_num(round(100 * min_coverage))}%
     coverage rule, so {cli::qty(sum(low))}{?its/their} {.field {val_name}}
     {?is/are} {.val {NA}}:",
    "*" = "{.val {utils::head(pct, 8)}}",
    "i" = "An aggregate over part of a group is not the group's figure. Pass
           {.code min_coverage = 0} to compute it anyway; the coverage columns
           say how much stands behind each row."
  ), class = "countryatlas_low_coverage", call = call)
  out
}

#' Aggregate by dated group membership
#'
#' Roll countries up to a group such as the EU or the OECD using the members of
#' each row's own year, not today's list. An "EU" series built from the current
#' 27 members misstates every year before 2020 and every year before an
#' accession; this builds it from whoever was a member at the time, under the
#' same coverage rule as [aggregate_regions()].
#'
#' @param data A country-level frame with an `iso3c` column, and a `year`
#'   column for a panel.
#' @param value The value column to aggregate (unquoted).
#' @param groups One or more group names (see [country_groups()]).
#' @param as_of `NULL` (default) uses each row's `year` when `data` has one
#'   (a bare year is 1 January of that year, as in [in_group()]), and the
#'   current membership otherwise. A single date or year applies one
#'   membership to every row.
#' @param fun,weight As in [aggregate_regions()].
#' @param min_coverage The smallest share of the group's members that has to
#'   report before an aggregate is computed. Default `2/3`, the World Bank's
#'   rule. `0` computes every group-year from whatever it has.
#'
#' @section Who counts as a member:
#' Coverage is measured against the group's full membership on that date,
#' taken from [country_groups_history], not against the members that happen to
#' be in `data`: a member with no row is counted as missing. That is the
#' difference from [aggregate_regions()], which can only count what it is
#' given. For `fun = "weighted_mean"` the weighted share is computed over the
#' members present, since an absent member's weight is unknown. A group with no
#' dated history (the Commonwealth, OPEC, AU, ECOWAS, CARICOM and PIF) warns
#' and uses the current membership for every year.
#'
#' @return A tibble of `group` (and `year` for a panel), the aggregated value,
#'   `n_countries` (members on that date), `n_reporting`, `coverage`, and for a
#'   weighted mean `coverage_weighted`.
#' @seealso [aggregate_regions()], [in_group()], [country_groups_history]
#' @export
#' @examples
#' pan <- data.frame(iso3c = rep(c("GBR", "FRA", "DEU", "HRV"), each = 2),
#'                   year = rep(c(2012, 2021), 4), gdp = 1:8)
#' # The United Kingdom counts in 2012 and not in 2021; Croatia the reverse.
#' aggregate_groups(pan, gdp, "EU", min_coverage = 0)
aggregate_groups <- function(data, value, groups, as_of = NULL, fun = "sum",
                             weight = NULL, min_coverage = 2/3) {
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  fun <- rlang::arg_match(fun, c("sum", "mean", "median", "min", "max",
                                 "weighted_mean"))
  check_number(min_coverage, "min_coverage", lo = 0, hi = 1)
  if (!is.character(groups) || !length(groups) || anyNA(groups)) {
    wdj_abort(c(
      "{.arg groups} must name at least one group.",
      "i" = "See {.fn country_groups} for the groups available."
    ))
  }
  groups <- unique(groups)
  # Validated by country_groups(), which names the groups that do exist.
  country_groups(groups)
  check_cols(data, c("iso3c", val_name))
  check_numeric_col(data, val_name)
  w_q <- rlang::enquo(weight)
  has_w <- !rlang::quo_is_null(w_q)
  if (fun == "weighted_mean" && !has_w) {
    wdj_abort('{.arg weight} is required when {.code fun = "weighted_mean"}.')
  }
  if (has_w && fun != "weighted_mean") {
    wdj_abort(c(
      '{.arg weight} is only used when {.code fun = "weighted_mean"}.',
      "x" = 'Got {.code fun = "{fun}"}, which ignores it.',
      "i" = 'Pass {.code fun = "weighted_mean"} to weight, or drop {.arg weight}.'
    ))
  }
  w_name <- if (has_w) quo_arg_name(w_q, "weight")
  if (has_w) {
    check_cols(data, w_name)
    check_numeric_col(data, w_name)
  }
  data <- tibble::as_tibble(dplyr::ungroup(sf_drop(data)))
  if (has_map_geometry(data)) {
    wdj_warn(c(
      "{.arg data} looks like it has map geometry attached.",
      "!" = "Aggregating it counts each country once per geometry row.",
      "i" = "Aggregate the country-level table first, then attach geometry."
    ))
  }
  panel <- is.null(as_of) && "year" %in% names(data)
  if (panel) check_numeric_col(data, "year")
  # `as_of` applies one membership to every row, and the rows are then grouped
  # by group alone, so a panel passed with it had its years added together.
  if (!is.null(as_of) && "year" %in% names(data)) {
    yrs <- unique(stats::na.omit(data$year))
    if (length(yrs) > 1L) {
      wdj_warn(c(
        "{.arg data} spans {length(yrs)} years, and {.arg as_of} applies one
         membership to all of them, so each group adds its years together.",
        "i" = "Drop {.arg as_of} to aggregate each year with that year's
               members, or filter to one year first."
      ), class = "countryatlas_panel")
    }
  }
  check_panel_unique(data,
    why = "A repeated country-year would count the same member twice.")
  # One date per row, or one for the whole frame, or none (today's members).
  when <- if (panel) {
    as_of_dates(data$year, nrow(data), call = environment())
  } else if (!is.null(as_of)) {
    rep(as_of_date(as_of, call = environment()), nrow(data))
  }
  keep <- c("iso3c", if (panel) "year", val_name, w_name)
  # Nothing in, nothing out: a frame with no rows reports on no group-year,
  # rather than on every group's whole membership as missing.
  if (!nrow(data)) {
    long <- data[0L, keep, drop = FALSE]
    long$group <- character()
    return(aggregate_core(long, val_name, by = c("group", if (panel) "year"),
                          fun, w_name = w_name, cw_name = w_name,
                          min_coverage = min_coverage))
  }
  hist <- countryatlas::country_groups_history
  parts <- lapply(groups, function(g) {
    member <- if (is.null(when)) {
      in_group(data$iso3c, g, "iso3c")
    } else in_group(data$iso3c, g, "iso3c", as_of = when)
    rows <- data[member %in% TRUE, keep, drop = FALSE]
    # The members the frame has no row for, date by date, so that a missing
    # member counts against coverage rather than out of it.
    dates <- if (is.null(when)) list(NULL) else as.list(unique(when[!is.na(when)]))
    absent <- lapply(dates, function(d) {
      m <- if (is.null(d) || !g %in% hist$group) {
        # An undated group has already been warned about by in_group().
        country_groups(g)$iso3c
      } else {
        sp <- hist[hist$group == g & hist$from <= d &
                     (is.na(hist$to) | hist$to > d), , drop = FALSE]
        if ("status" %in% names(sp)) sp <- sp[sp$status == "member", , drop = FALSE]
        unique(sp$iso3c)
      }
      have <- if (is.null(d)) data$iso3c else data$iso3c[when %in% d]
      miss <- setdiff(m, have)
      if (!length(miss)) return(NULL)
      a <- tibble::tibble(iso3c = miss)
      if (panel) a$year <- as.numeric(format(d, "%Y"))
      a
    })
    rows <- dplyr::bind_rows(c(list(rows), absent))
    rows$group <- rep(g, nrow(rows))
    rows
  })
  long <- dplyr::bind_rows(parts)
  long <- long[, c("group", setdiff(names(long), "group")), drop = FALSE]
  # Absent members carry no value and no weight, so they count as members
  # that did not report.
  if (!val_name %in% names(long)) long[[val_name]] <- numeric(nrow(long))
  aggregate_core(long, val_name, by = c("group", if (panel) "year"), fun,
                 w_name = w_name, cw_name = w_name,
                 min_coverage = min_coverage)
}

#' Each country's share of the world total
#'
#' Adds a column giving each country's value as a share of the (year's) world
#' total -- e.g. share of global emissions or GDP. Operates within `year` when a
#' panel is supplied. A `dplyr` grouping on `data` is ignored -- the denominator
#' is always the world (or the year's) total, never the group's.
#'
#' @param data A country-level (or panel) data frame.
#' @param value The value column (unquoted).
#' @param suffix Suffix for the new column (default `"_share"`).
#'
#' @return `data` with a share column added: a proportion in `[0, 1]` when no
#'   value is negative. Negative values are the caller's business and are
#'   summed as they are, so their shares fall outside that range.
#' @export
#' @examples
#' df <- data.frame(iso3c = c("USA", "CHN"), co2 = c(5, 10))
#' share_of_world(df, co2)
share_of_world <- function(data, value, suffix = "_share") {
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  if (!val_name %in% names(data)) {
    wdj_abort("Column {.val {val_name}} not found in {.arg data}.")
  }
  check_numeric_col(data, val_name)
  check_string(suffix, "suffix")
  # A repeated country-year is counted twice in the total, so the shares stop
  # describing the world once: a frame with USA-2020 duplicated gave USA the
  # two shares 0.1 and 0.7 against a denominator that included it twice.
  check_panel_unique(data,
    why = "A repeated country-year is counted twice in the total, so the shares
           do not describe the world once.")
  new_col <- paste0(val_name, suffix)
  warn_overwrite(data, new_col)
  # On a grouped frame with no `year`, the sum() below is per group, so a "share
  # of the world" silently became a share of the group: grouped by continent the
  # column summed to 5 instead of 1. A panel was already safe by accident, since
  # group_by(year) replaces the caller's groups -- so warn only where it mattered.
  grouped <- inherits(data, "grouped_df")
  data <- dplyr::ungroup(data)
  has_year <- "year" %in% names(data)
  if (grouped && !has_year) {
    wdj_warn(c(
      "{.arg data} is grouped; the grouping is ignored.",
      "!" = "The share is of the world total, not the group's.",
      "i" = "For a within-group share use
             {.code mutate(x_share = x / sum(x, na.rm = TRUE))}."
    ))
  }
  out <- if (has_year) dplyr::group_by(data, .data$year) else data
  out <- dplyr::mutate(
    out,
    "{new_col}" := { .wdj_tot <- sum(.data[[val_name]], na.rm = TRUE); if (!is.finite(.wdj_tot) || .wdj_tot == 0) NA_real_ else .data[[val_name]] / .wdj_tot }
  )
  out <- wdj_return_frame(dplyr::ungroup(out))
  # A row with no year has no year's total to be a share of. group_by(year)
  # made the undated rows a phantom year of their own, so two of them came
  # back as 0.5 and 0.5, each other's share of a world that is only them.
  if (has_year) out <- na_where_no_year(out, new_col)
  # The guard in the mutate above is right -- a zero or non-finite total would
  # divide to NaN or Inf -- but it was the silent one of the three. per_capita()
  # and to_ppp() both report an unusable denominator, under the same two
  # condition classes; this returned a column of NA and said nothing, which
  # reads as "these countries have no share" rather than "there was no total to
  # take a share of". A value that is present while its share is NA can only
  # mean the total was unusable, so that identifies the rows exactly.
  bad <- is.na(out[[new_col]]) & !is.na(out[[val_name]]) &
    (if (has_year) !is.na(out$year) else TRUE)
  if (any(bad)) {
    if (all(bad)) {
      wdj_warn(c(
        "No usable {.field {val_name}} total, so no share could be computed.",
        "i" = "A total must be finite and non-zero; {.field {new_col}} is
               {.val {NA}} throughout."
      ), class = "countryatlas_no_rates")
    } else if (has_year) {
      yrs <- unique(out$year[bad])
      wdj_warn(c(
        "No usable {.field {val_name}} total for {length(yrs)} year{?s}.",
        "*" = "{.val {yrs}}",
        "i" = "A total must be finite and non-zero; {.field {new_col}} is
               {.val {NA}} for {sum(bad)} row{?s}."
      ), class = "countryatlas_unusable_rows")
    } else {
      # Gated on has_year: with no year column `out$year` is NULL, so the
      # branch above counted NULL and reported "for 0 years" followed by an
      # empty bullet -- and tibble warned "Unknown or uninitialised column".
      # A cross-section reaches this whenever the total is unusable and some
      # value is NA.
      wdj_warn(c(
        "No usable {.field {val_name}} total for {sum(bad)} row{?s}.",
        "i" = "A total must be finite and non-zero; {.field {new_col}} is
               {.val {NA}} there."
      ), class = "countryatlas_unusable_rows")
    }
  }
  out
}
