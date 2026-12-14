# Analysis helpers --------------------------------------------------------------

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

#' Add rank, percentile and z-score
#'
#' Adds `rank`, `percentile` and `z_score` for a value column, optionally within
#' a group (region, year, ...), for "top 10" tables and labelling.
#'
#' @param data A data frame.
#' @param value The value column to rank (unquoted).
#' @param within Optional grouping column(s) (unquoted or character) to rank
#'   within.
#' @param desc Rank descending (largest = rank 1); default `TRUE`. This affects
#'   `rank` only: `percentile` is always the percentile of the *value* (0 is the
#'   lowest value), so under `desc = FALSE` rank 1 has percentile 0.
#'
#' @section Panels:
#' With no `within`, every row is ranked against every other. On a panel that
#' pools the years: a country's 2020 and its 2000 compete for the same ranks,
#' and `z_score` carries the time trend. So a frame whose `year` holds more
#' than one value warns (class `countryatlas_panel`); `within = year` ranks
#' countries within each year, which is nearly always what is meant.
#'
#' @return `data` with `rank`, `percentile` and `z_score` columns added.
#' @export
#' @examples
#' df <- data.frame(iso3c = c("USA", "CHN", "IND"), gdp = c(21, 17, 3))
#' rank_countries(df, gdp)
rank_countries <- function(data, value, within = NULL, desc = TRUE) {
  check_bool(desc, "desc")
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  if (!val_name %in% names(data)) {
    wdj_abort("Column {.val {val_name}} not found in {.arg data}.")
  }
  check_numeric_col(data, val_name)
  within_q <- rlang::enquo(within)
  if (!rlang::quo_is_null(within_q)) {
    # The fallback is deliberate: `within = c("region", "income")` is a call,
    # so as_name() cannot read it and the names have to be evaluated. But it
    # swallowed every other call too -- `within = q * 2` evaluated to numbers,
    # was coerced to strings and handed to all_of() as column names, surfacing
    # as dplyr's "non-numeric argument to binary operator". Only a character
    # vector is a column list; anything else gets the message every other
    # column argument here gives.
    within_cols <- tryCatch(
      rlang::as_name(within_q),
      error = function(e) {
        val <- tryCatch(rlang::eval_tidy(within_q), error = function(e2) NULL)
        if (is.character(val)) as.character(val) else {
          quo_arg_name(within_q, "within")
        }
      }
    )
    check_cols(data, within_cols)
    data <- dplyr::group_by(data, dplyr::across(dplyr::all_of(within_cols)))
  } else {
    # `within` is the only thing that should decide the ranking scope. A grouped
    # frame arriving from upstream in the pipe would otherwise be honoured by
    # mutate() below, silently turning the documented global ranking into a
    # within-group one. Every other function here likewise imposes its own
    # grouping rather than inheriting the caller's.
    data <- dplyr::ungroup(data)
    # A panel ranked with no `within` pools every country-year: France 2020
    # ranked 1 and France 2000 ranked 6, and z_score was computed across all
    # six rows, so a time trend leaked into a cross-country score. The sibling
    # verbs that need one row per country already say so with this class.
    if ("year" %in% names(data)) {
      yrs <- unique(stats::na.omit(data$year))
      if (length(yrs) > 1L) {
        wdj_warn(c(
          "{.arg data} spans {length(yrs)} years, and the ranks pool all of
           them.",
          "x" = "Each country-year is ranked against every other, so
                 {.field z_score} mixes the time trend into a cross-country
                 score.",
          "i" = "Use {.code within = year} to rank countries within each year."
        ), class = "countryatlas_panel")
      }
    }
  }
  ord <- if (isTRUE(desc)) function(x) dplyr::desc(x) else function(x) x
  # A repeated country-year is ranked twice: on a frame with USA-2020 duplicated
  # the same country came back holding ranks 1 and 3, which no reading of the
  # output can reconcile. interpolate_missing() and complete_years() already
  # report this shape; ranking has at least as much reason to.
  check_panel_unique(data,
    why = "A repeated country-year is ranked twice, so one country holds two
           different ranks.")
  warn_overwrite(data, c("rank", "percentile", "z_score"))
  # scale() drops NA (colMeans(na.rm = TRUE)) but not an infinity, which runs
  # straight through the mean and the SD -- so ONE Inf turned every z_score to
  # NaN while `rank` and `percentile`, both rank-based and both untroubled by
  # an infinity, still looked correct. A silent all-NaN column beside two
  # plausible ones is the easiest kind of corruption to miss.
  n_inf <- sum(is.infinite(data[[val_name]]))
  if (n_inf) {
    wdj_warn(c(
      "{n_inf} value{?s} in {.field {val_name}} {?is/are} infinite, so
       {.field z_score} is undefined.",
      "i" = "{.field rank} and {.field percentile} are rank-based and are
             unaffected. Returning {.code NA} for {.field z_score}."
    ), class = "countryatlas_undefined_index")
  }
  out <- dplyr::mutate(
    data,
    rank = dplyr::min_rank(ord(.data[[val_name]])),
    percentile = dplyr::percent_rank(.data[[val_name]]),
    z_score = zscore_finite(.data[[val_name]])
  )
  # ungroup() alone only strips the grouping: with no `within`, the frame is
  # ungrouped above, so mutate() left a data.frame a data.frame and this verb
  # returned one where its siblings return a tibble. The four other verbs here
  # ended the same way and happened to be safe only because group_by() had
  # already made `out` a tibble -- one edit away from the same bug.
  wdj_return_frame(out)
}

#' Fill or interpolate panel gaps
#'
#' Completes a panel so every country has every year, optionally filling missing
#' values by carry-forward (`"locf"`) or linear interpolation (`"linear"`) so
#' animations do not flicker on missing years.
#'
#' @param data A panel with `iso3c` and `year`.
#' @param years The full set of years to complete to. Defaults to the observed
#'   min:max.
#' @param value Optional value column(s) (character) to fill. If `NULL`, all
#'   numeric columns except `year` are filled.
#' @param method `"none"` (default; just complete the grid), `"locf"` or
#'   `"linear"`.
#'
#' @return A completed (and optionally filled) panel tibble -- or an `sf`
#'   frame, if `data` was one; each invented row carries its country's geometry.
#' @export
#' @examples
#' df <- data.frame(iso3c = "USA", year = c(2000L, 2002L), gdp = c(1, 3))
#' complete_years(df, 2000:2002, method = "linear")
complete_years <- function(data, years = NULL, value = NULL,
                           method = c("none", "locf", "linear")) {
  method <- rlang::arg_match(method)
  if (!all(c("iso3c", "year") %in% names(data))) {
    wdj_abort("{.arg data} must have {.field iso3c} and {.field year} columns.")
  }
  # The `years` argument below is checked carefully; the `year` *column* was
  # not. A character one reached dplyr's "Can't join `x$year` with `y$year` due
  # to incompatible types", which names dplyr's internals rather than the
  # column, and a factor got base R's bare "'min' not meaningful for factors".
  # Both come straight out of a CSV read.
  check_numeric_col(data, "year")
  # And non-missing: the span is inferred with seq(min(year), max(year)), which
  # on a single NA gives base R's "'from' must be a finite number" -- naming
  # neither the column nor the package. The `years` *argument* has been checked
  # for NA all along; the column it defaults from had not. One blank year cell
  # in a CSV is enough.
  if (nrow(data) && anyNA(data$year)) {
    wdj_abort(c(
      "{.field year} must not contain missing values.",
      "x" = "{sum(is.na(data$year))} of {nrow(data)} row{?s} ha{?s/ve} no year.",
      "i" = "A year grid cannot be completed around a row whose year is
             unknown. Drop or fill those rows first."
    ))
  }
  check_panel_unique(data)
  # A frame with no rows has no span to infer, so leave `years` alone rather
  # than reaching seq(min(numeric(0)), max(numeric(0))).
  if (is.null(years) && nrow(data)) {
    years <- seq(min(data$year), max(data$year))
  }
  # as.integer() turned a non-numeric `years` into NA with only base R's "NAs
  # introduced by coercion" warning, and a zero-length one silently completed
  # nothing. Anything the caller passed is still checked, 0 rows or not.
  if (!is.null(years)) {
    # Function or environment first: anyNA() below errors outright on an
    # environment ("environments cannot be coerced to other types"), inside
    # the condition, and {.val } in the message would die on a closure -- so
    # neither reached the intended error. Same guard as check_string().
    if (is.function(years) || is.environment(years)) {
      wdj_abort(c(
        "{.arg years} must be a non-empty numeric vector without {.code NA}.",
        "x" = "Got {.cls {class(years)[1]}}."
      ))
    }
    if (!is.numeric(years) || !length(years) || anyNA(years)) {
      wdj_abort(c(
        "{.arg years} must be a non-empty numeric vector without {.code NA}.",
        "x" = if (!length(years)) "Got 0 values." else "Got {.val {years}}."
      ))
    }
    years <- as.integer(years)
  }

  measures <- setdiff(names(data)[vapply(data, is.numeric, logical(1))], "year")
  value_expr <- substitute(value)
  value <- tryCatch(force(value), error = function(e) {
    abort_bare_column(value_expr, "value", e)
  })
  if (is.null(value)) {
    value <- measures
  } else {
    check_cols(data, value)
  }

  # Nothing to complete: no countries to complete for, and no span to complete
  # over. Every other panel helper returns 0 rows for a 0-row frame; this one
  # died inside seq() on "'from' must be a finite number", or -- with `years`
  # supplied -- on tidyr's "Can't recycle `year` (size 3) to size 0".
  if (!nrow(data)) return(wdj_return_frame(data))

  # Carry static attributes (country name, region, ...) into the rows `complete()`
  # invents. Excluding only `value` here meant a numeric column the caller left
  # out of `value` counted as an attribute and got carry-filled -- so naming
  # *fewer* columns fabricated *more* data, and even `method = "none"` ("just
  # complete the grid") invented figures. Every measure column is excluded,
  # named or not; an unnamed one stays NA in the new rows.
  static <- setdiff(names(data), c("year", measures, value))

  # Keyed on unit_key(), not iso3c: two rows whose iso3c did not resolve were
  # one country to group_by(), so they shared a single completed year grid and
  # the geometry carry below -- which matched on iso3c, where NA matches NA --
  # copied one unidentified country's polygon onto the other's invented rows.
  # iso3c is filled downup like the other static columns now that it is no
  # longer the grouping column; it is constant within a unit either way.
  # Sorted by year before anything is carried. complete() lays the requested
  # grid out first and appends the rows it did not ask for (a year the data
  # has but `years` omits) after it, so a panel of 1999 and 2001 completed to
  # 2000:2002 came back as 2000, 2001, 2002, 1999. "locf" then carried in row
  # order, not time order: 2000 stayed NA though 1999 held a value, and the
  # frame came back out of order. "linear" sorted for itself; "locf" did not.
  out <- data %>%
    group_by_unit() %>%
    tidyr::complete(year = years) %>%
    dplyr::arrange(.data$year, .by_group = TRUE) %>%
    tidyr::fill(dplyr::all_of(setdiff(static, ".wdj_unit")),
                .direction = "downup")

  if (method == "locf") {
    out <- tidyr::fill(out, dplyr::all_of(value), .direction = "down")
  } else if (method == "linear") {
    out <- out %>%
      dplyr::arrange(year_sort_key(.data$year), .by_group = TRUE) %>%
      dplyr::mutate(dplyr::across(
        dplyr::all_of(value),
        ~ wdj_interp_linear(.data$year, .x)
      ))
  }
  # Two separate sf problems here. First: tidyr::complete() gives an invented
  # row an *empty* geometry rather than NA, so the tidyr::fill() above skips it
  # -- nothing is missing as far as fill() is concerned -- and every completed
  # year came back with no shape at all. That defeats the stated purpose:
  # a panel completed so an animation "does not flicker on missing years"
  # instead rendered those years blank. Geometry is static per country, so
  # carry each country's own shape across its invented rows.
  if (is_sf(data)) {
    gcol <- attr(data, "sf_column")
    if (!is.null(gcol) && gcol %in% names(out) && inherits(out[[gcol]], "sfc")) {
      g <- out[[gcol]]
      gone <- sf::st_is_empty(g)
      if (any(gone) && any(!gone)) {
        # On the unit key, which unit_key() never leaves NA -- matching on iso3c
        # paired an invented row with whatever other unresolved row had a
        # shape, because match() treats NA as equal to NA.
        src <- which(!gone)[match(out$.wdj_unit[gone], out$.wdj_unit[!gone])]
        have <- !is.na(src)
        g[which(gone)[have]] <- g[src[have]]
        out[[gcol]] <- g
      }
    }
  }
  # Second: complete() drops the `sf` class while leaving that column intact,
  # so the frame was unplottable even once the geometry was right.
  wdj_return_frame(wdj_restore_sf(out, data))
}

# Linear interpolation of interior NAs (no extrapolation beyond observed range).
wdj_interp_linear <- function(x, y) {
  # approx() coerces a factor x with as.numeric(), which yields LEVEL INDICES:
  # a factor year interpolated against 1, 2, 3, 4 in level order instead of
  # against the years themselves, so with rule = 1 the targets fell outside the
  # anchors and came back NA -- an unfilled gap where the numeric-year panel
  # filled it, and no warning. See year_sort_key(); a Date x is left alone and
  # still goes through approx() numerically, as before.
  x <- year_sort_key(x)
  # An anchor needs a position as well as a value. A row with no year handed
  # approx() an NA x, which it drops, so a country with two observations,
  # one of them undated, left a single anchor and approx() died on "need at
  # least two non-NA values to interpolate" inside a dplyr across() error.
  ok <- !is.na(y) & !is.na(x)
  if (sum(ok) < 2L) return(y)
  # approx() collapses tied x-values to their mean, and says so with a warning
  # that reaches the caller through dplyr as "There was 1 warning in
  # `dplyr::mutate()`" -- naming neither the column nor the cause. A tie here
  # can only be a repeated country-year, which the callers now report by name,
  # so this adds nothing. Muffled by message so any other warning still gets
  # through.
  withCallingHandlers(
    stats::approx(x[ok], y[ok], xout = x, rule = 1)$y,
    warning = function(w) {
      if (grepl("collapsing to unique", conditionMessage(w), fixed = TRUE)) {
        invokeRestart("muffleWarning")
      }
    })
}

#' Year-on-year (or compound) growth rate
#'
#' Adds a growth-rate column to a panel: either the period-over-period change
#' (`"yoy"`) or the compound annual growth rate from the first observed year
#' (`"cagr"`), computed per country.
#'
#' @param data A panel with `iso3c` and `year`.
#' @param value The value column (unquoted).
#' @param type `"yoy"` (default, period-over-period) or `"cagr"` (compound
#'   annual growth rate vs. the first non-`NA` year).
#'   `"cagr"` needs a positive ratio at both ends, so a negative value gives
#'   `NA` for that row and a non-positive or infinite base year gives `NA`
#'   for that country, each with a warning; a value of exactly `0` is a
#'   legitimate annualised -100%. `"yoy"` is a plain ratio change and is defined for
#'   negative values, but not after a zero or an infinity: neither has a
#'   ratio, so that row is `NA` (with a warning) rather than `Inf` or -100%.
#' @param suffix Suffix for the new column (default `"_growth"`).
#' @param by How the previous value is found for `"yoy"`. `"year"` (default)
#'   takes the same country's value one year earlier, and `NA` where that year
#'   is absent, so a gap in the panel can never pass for a one-year change.
#'   `"row"` takes the previous observation, whatever its year -- the 3.0.0
#'   behaviour, for a panel that is irregular by design -- and warns when the
#'   years are not consecutive. A period column whose labels are not years
#'   (`"pre-war"`) needs `"row"`. `"cagr"` always divides by the actual span
#'   of years.
#'
#' @return `data` with a growth-rate column added (a proportion, so 0.03 = 3%).
#'   Rows come back sorted by `iso3c` then `year`: the calculation reads each
#'   country's series in time order, so a row-aligned vector held alongside
#'   `data` will no longer line up.
#' @export
#' @examples
#' df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(100, 110, 121))
#' growth_rate(df, gdp)
growth_rate <- function(data, value, type = c("yoy", "cagr"),
                        suffix = "_growth", by = c("year", "row")) {
  type <- rlang::arg_match(type)
  by <- rlang::arg_match(by)
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  check_panel_cols(data, val_name)
  check_numeric_col(data, val_name)
  check_string(suffix, "suffix")
  new_col <- paste0(val_name, suffix)
  # Only a row-keyed "yoy" needs this: "cagr" divides by the actual year span,
  # and a year-keyed "yoy" gives NA across a gap, so a gap is handled there.
  if (identical(type, "yoy") && identical(by, "row")) {
    warn_irregular_years(data, "the growth rate")
  }
  if (identical(type, "yoy") && identical(by, "year")) year_number(data$year)
  # ... and only "cagr" needs a numeric year, because only it does arithmetic
  # on one. A character year reached `.data$year - y0` and surfaced as a dplyr
  # mutate error quoting an internal expression rather than naming the column.
  # Guarding both branches would reject input that "yoy" handles correctly.
  if (identical(type, "cagr")) check_numeric_col(data, "year")
  warn_overwrite(data, new_col)
  out <- data %>%
    group_by_unit() %>%
    dplyr::arrange(year_sort_key(.data$year), .by_group = TRUE)
  n_zero <- 0L
  n_inf <- 0L
  inf_base <- character(0)
  zero_base <- character(0)
  out <- if (type == "yoy") {
    # A change from zero has no ratio: 5 after 0 divided to Inf and 0 after 0
    # to NaN, both in silence. "cagr" refuses a non-positive base for the same
    # reason, and per_capita(), deflate(), to_ppp() and index_to() all give NA
    # for a zero denominator rather than let an infinity run into every scale
    # and summary downstream: a map of the column drew the country as
    # no-data while its value read as the largest growth in the table.
    # An infinite previous value has no ratio either: anything finite over it
    # is 0, so the row after an Inf came back as -1 -- a confident -100% for a
    # series that simply went on -- while the Inf row itself reads Inf, which
    # is honest. Same NA as after a zero, reported alongside it.
    if (identical(by, "year")) {
      out$.wdj_prev <- lag_by_year(out, val_name, 1L)
    } else {
      out <- dplyr::mutate(out, .wdj_prev = dplyr::lag(.data[[val_name]]))
    }
    out <- dplyr::mutate(
      out,
      "{new_col}" := num_ifelse(is.finite(.data$.wdj_prev) & .data$.wdj_prev != 0,
                                .data[[val_name]] / .data$.wdj_prev - 1)
    )
    n_zero <- sum(!is.na(out$.wdj_prev) & out$.wdj_prev == 0 &
                    !is.na(out[[val_name]]))
    n_inf <- sum(is.infinite(out$.wdj_prev) & !is.na(out[[val_name]]))
    out$.wdj_prev <- NULL
    out
  } else {
    out <- dplyr::mutate(
      out,
      .wdj_inf_base = is.infinite(
        .data[[val_name]][which(!is.na(.data[[val_name]]))[1]]),
      .wdj_zero_base = .data[[val_name]][which(!is.na(.data[[val_name]]))[1]] == 0,
      "{new_col}" := {
        base_i <- which(!is.na(.data[[val_name]]))[1]
        v0 <- .data[[val_name]][base_i]; y0 <- .data$year[base_i]
        n <- .data$year - y0
        # `v0 > 0` guarded the base but not the current value, and a
        # fractional power of a negative ratio is NaN -- so one negative year
        # in an otherwise positive series put a bare NaN in the column,
        # silently. Only a *negative* current value is excluded: a value of
        # exactly 0 gives (0)^(1/n) - 1 = -1, an annualised -100%, which is
        # both correct and the informative answer for a series that went to
        # nothing. A non-positive base stays NA as before -- there is no ratio
        # to take.
        # is.finite(v0), not !is.na(): an infinite base put every later year
        # at (x / Inf)^(1/n) - 1 = -1, an annualised -100% for a country whose
        # series had only started with a division by zero.
        ifelse(n > 0 & is.finite(v0) & v0 > 0 & !is.na(.data[[val_name]]) &
                 .data[[val_name]] >= 0,
               (.data[[val_name]] / v0)^(1 / n) - 1, NA_real_)
      }
    )
    inf_base <- sort(unique(unit_label(out[out$.wdj_inf_base %in% TRUE, ,
                                           drop = FALSE])))
    zero_base <- sort(unique(unit_label(out[out$.wdj_zero_base %in% TRUE, ,
                                            drop = FALSE])))
    out$.wdj_inf_base <- NULL
    out$.wdj_zero_base <- NULL
    out
  }
  out <- wdj_return_frame(na_where_no_year(out, new_col))
  if (type == "cagr") {
    warn_cagr_negative(out, val_name, new_col, skip = c(inf_base, zero_base))
  }
  if (n_inf) {
    wdj_warn(c(
      "{n_inf} row{?s} follow{?s/} an infinite {.field {val_name}}, so
       {.field {new_col}} is {.val {NA}} there.",
      "i" = "Nothing finite has a ratio to an infinity; it would read as a
             growth of -100%."
    ), class = "countryatlas_infinite_base")
  }
  if (length(inf_base)) {
    wdj_warn(c(
      "{length(inf_base)} countr{?y/ies} start{?s/} from an infinite
       {.field {val_name}}, so {.field {new_col}} is {.val {NA}} for
       {cli::qty(length(inf_base))}{?it/them}:",
      "*" = "{.val {utils::head(inf_base, 8)}}",
      "i" = "A compound rate needs a finite base; an infinity is usually a
             division by zero upstream."
    ), class = "countryatlas_infinite_base")
  }
  # A zero base is the same NA for the whole country, and it was the one
  # unusable base that said nothing (a negative one is reported with the
  # negative rows, an infinite one above) -- or, when it was every country's,
  # was blamed on the series being too short.
  if (length(zero_base)) {
    wdj_warn(c(
      "{length(zero_base)} countr{?y/ies} start{?s/} from a zero
       {.field {val_name}}, so {.field {new_col}} is {.val {NA}} for
       {cli::qty(length(zero_base))}{?it/them}:",
      "*" = "{.val {utils::head(zero_base, 8)}}",
      "i" = "A compound rate needs a positive base year."
    ), class = "countryatlas_zero_base")
  }
  if (n_zero) {
    wdj_warn(c(
      "{n_zero} row{?s} follow{?s/} a zero {.field {val_name}}, so
       {.field {new_col}} is {.val {NA}} there.",
      "i" = "A change from zero has no ratio; it would divide to {.val {Inf}}."
    ), class = "countryatlas_zero_base")
  } else if (!n_inf && !length(inf_base) && !length(zero_base)) {
    # Only when zeros are not the reason: "needs two years for the same
    # country" is the wrong diagnosis for a series that has them.
    warn_all_na_result(out, val_name, new_col,
                       "A growth rate needs two years for the same country.")
  }
  out
}

# A row whose year is missing cannot be placed in time, so it has no
# neighbour to be compared with. arrange() sorts it last within its country,
# which made it the "next year" after the latest real one: lag_by_country()
# handed it that year's value and growth_rate() a change from it: numbers
# for a row that has no position in the series. The rows around it were never
# affected, since a row sorted last is nobody's predecessor.
na_where_no_year <- function(out, new_col) {
  gone <- is.na(out$year)
  if (any(gone)) out[[new_col]][gone] <- NA
  out
}

# Say when CAGR had to skip rows because a value was negative. Every
# neighbouring measure reports this -- theil() drops non-positive values and
# says so, gini() warns about negatives, sigma_convergence() warns when no
# value is positive, beta_convergence() errors -- and growth_rate() itself
# warns via warn_all_na_result() when *every* row comes back NA. Only the
# partial case was mute, which is the case a real series actually hits: a
# deficit, a net flow or a balance dipping below zero for a single year.
warn_cagr_negative <- function(out, val_name, new_col, skip = character(0),
                               call = rlang::caller_env()) {
  v <- out[[val_name]]
  # `skip`: countries whose base year was unusable. Their rows are NA for that
  # reason, and reported with it; counting them here said it twice.
  own <- !unit_label(out) %in% skip
  n_bad <- sum(own & !is.na(v) & v < 0 & is.na(out[[new_col]]))
  if (!n_bad) return(invisible(out))
  # Silent when nothing resolved at all: warn_all_na_result() covers that case
  # and says something more useful about it.
  if (all(is.na(out[[new_col]]))) return(invisible(out))
  wdj_warn(c(
    "{n_bad} row{?s} had a negative {.field {val_name}}, so
     {.field {new_col}} is {.code NA} there.",
    "i" = "A compound annual rate needs a positive ratio at both ends.
           {.code type = \"yoy\"} is defined for negative values."
  ), class = "countryatlas_cagr_negative", call = call)
  invisible(out)
}

#' Rebase a series to an index (base year = 100)
#'
#' Rescales a value column so the chosen base year equals `to` (100 by default),
#' per country -- the standard way to compare trajectories that start at very
#' different levels.
#'
#' @param data A panel with `iso3c` and `year`.
#' @param value The value column (unquoted).
#' @param base_year The year set equal to `to`. A country that has no row for
#'   this year indexes to `NA` rather than stopping the call, because the
#'   rebasing is per country and a partial answer is still a real one. That
#'   also means a `base_year` no row anywhere carries -- including any
#'   non-integer value, which no year can equal -- yields an all-`NA` column
#'   rather than an error. [deflate()], whose rebasing is global, refuses such
#'   a year instead; check with `base_year %in% data$year` if you need that.
#' @param to The index value the base year maps to (default `100`).
#' @param suffix Suffix for the new column (default `"_index"`).
#'
#' @return `data` with an index column added. The column is `NA` for any
#'   country whose series does not cover `base_year` (see the note there). A
#'   negative base-year value is indexed as it is, so that country's index
#'   runs opposite to its series.
#' @export
#' @examples
#' df <- data.frame(iso3c = "USA", year = 2000:2002, gdp = c(50, 55, 60))
#' index_to(df, gdp, base_year = 2000)
#'
#' # A base year the data does not have gives NA, not an error:
#' index_to(df, gdp, base_year = 1999)
index_to <- function(data, value, base_year, to = 100, suffix = "_index") {
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  check_panel_cols(data, val_name)
  check_numeric_col(data, val_name)
  # deflate(), the sibling with the same argument, says "`base_year` is
  # required."; omitting it here reached check_number() and gave base R's
  # 'argument "base_year" is missing, with no default' instead. (The stricter
  # numeric-only contract below is deliberate and stays: unlike deflate()'s
  # global rebasing, index_to() is per-country, and its error already reports
  # the value the caller actually supplied rather than a coerced day count.)
  if (missing(base_year)) wdj_abort("{.arg base_year} is required.")
  check_number(base_year, "base_year")
  check_number(to, "to")
  check_string(suffix, "suffix")
  # NOT check_numeric_col(data, "year"). This verb only *matches* on the year,
  # it does no arithmetic with it, and `"2000" == 2000` is TRUE in R -- so a
  # character year works here and is deliberately allowed (test-degenerate-
  # input.R pins that, alongside the four verbs that do arithmetic and so do
  # require a number).
  #
  # A Date or POSIXct year is the one shape that cannot work: `==` coerces the
  # *number* to that class, so `as.Date("2000-01-01") == 2000` compares against
  # 1970-01-01 + 2000 days and is FALSE for every row. Every base came back
  # empty and the whole column came back NA, in silence. read.csv() with a
  # date-parsing reader produces exactly this column.
  if (inherits(data$year, c("Date", "POSIXct", "POSIXlt"))) {
    wdj_abort(c(
      "{.field year} is {.obj_type_friendly {data$year}}, which cannot be
       matched against {.arg base_year}.",
      "x" = "{.code ==} would compare it against {.val {base_year}} read as a
             date, which is true for no row, so every value would come back
             {.val {NA}}.",
      "i" = "Use the calendar year itself:
             {.code data$year <- as.integer(format(data$year, \"%Y\"))}."
    ), class = "countryatlas_date_year")
  }
  new_col <- paste0(val_name, suffix)
  warn_overwrite(data, new_col)
  # A country with no usable base-year value comes back all NA. That is the
  # documented behaviour and stays -- but say which countries, exactly as
  # deflate() does, because an NA row is otherwise indistinguishable from a
  # country the source had no data for at all. With a `base_year` the panel
  # does not cover at all this names every country, which is the signal that
  # was missing entirely.
  missing_base <- units_without_base(data, val_name, base_year)
  if (length(missing_base)) {
    wdj_warn(c(
      "{length(missing_base)} countr{?y/ies} ha{?s/ve} no usable {base_year}
       value; {.field {new_col}} is all {.val {NA}} for
       {cli::qty(length(missing_base))}{?it/them}:",
      "*" = "{.val {utils::head(sort(unique(missing_base)), 8)}}",
      "i" = "Choose a {.arg base_year} the panel covers, or drop those
             countries first."
    ), class = "countryatlas_no_base_year")
  }
  out <- data %>%
    group_by_unit() %>%
    dplyr::mutate(
      "{new_col}" := {
        # !is.na() first: `year == base_year` is NA for a missing year, and
        # x[c(NA, TRUE)] returns an NA element *before* the real match, so
        # [1] picked up the NA and the whole country indexed to NA. Which
        # happened depended on row order -- the same three rows gave
        # 100/150/50 with the missing year last and NA/NA/NA with it first.
        base <- .data[[val_name]][
          !is.na(.data$year) & .data$year == base_year][1]
        # !is.finite() rather than is.na(): it covers NA and NaN exactly as
        # before and adds the infinite base this missed. An Inf base made
        # every other year of that country `finite / Inf` -- a plain, entirely
        # plausible 0 -- so a country read as having collapsed to nothing
        # while its neighbours indexed correctly. The three unusable bases
        # already here return NA; an infinite one is the fourth.
        if (length(base) == 0L || !is.finite(base) || base == 0) NA_real_
        else .data[[val_name]] / base * to
      }
    )
  wdj_return_frame(out)
}

#' Pairwise correlation of indicators on the spine
#'
#' Which indicators move together across countries? Computes pairwise
#' correlations between indicator columns (pairwise-complete, so patchy
#' coverage doesn't shrink every pair to the common subset), with the per-pair
#' `n` reported so a headline `r` computed on 12 countries can't masquerade as
#' a world fact.
#'
#' @param data A country-level (or map-ready) data frame; map-ready frames are
#'   reduced to one row per country first, so the reported `n` counts countries
#'   rather than geometry rows.
#' @param ... <[`tidy-select`][dplyr::dplyr_tidy_select]> Indicator columns to
#'   correlate. If empty, all numeric columns except coordinates, `year` and
#'   other structural columns are used.
#' @param method `"pearson"` (default) or `"spearman"`.
#' @param min_n Minimum number of complete pairs for a correlation to be
#'   reported (default `3`).
#' @param by_year If `TRUE`, correlate within each year of a panel and return
#'   one table per year, stacked with a leading `year` column. `FALSE`
#'   (default) wants one row per country and, handed a panel, keeps each
#'   country's earliest year with a warning.
#' @param weight Optional column (unquoted), typically population, to weight
#'   each country by. Unweighted, every country counts once (Milanovic's
#'   "concept 1"); weighted by population, a correlation describes the average
#'   person rather than the average country ("concept 2"). A Spearman
#'   correlation is weighted on the ranks.
#'
#' @return A tibble with one row per indicator pair: `var_x`, `var_y`, `r`,
#'   `n` (complete pairs), sorted by `|r|` descending; with `by_year = TRUE`,
#'   the same per year, led by `year`.
#' @export
#' @examples
#' correlate_indicators(countryatlas::world_snapshot$countries)
#' # weighted by population: the correlation for the average person
#' correlate_indicators(countryatlas::world_snapshot$countries,
#'                      gdp_per_capita, life_expectancy, weight = population)
correlate_indicators <- function(data, ..., method = c("pearson", "spearman"),
                                 min_n = 3, by_year = FALSE, weight = NULL) {
  # An NA gave "missing value where TRUE/FALSE needed" and a length-2 value "the
  # condition has length > 1" -- the tell-tale unchecked-scalar messages.
  check_number(min_n, "min_n", lo = 1, hi = .Machine$integer.max)
  method <- rlang::arg_match(method)
  check_bool(by_year, "by_year")
  w_q <- rlang::enquo(weight)
  w_name <- if (!rlang::quo_is_null(w_q)) quo_arg_name(w_q, "weight")
  if (!is.null(w_name)) {
    check_cols(data, w_name)
    check_numeric_col(data, w_name)
  }
  if (isTRUE(by_year)) {
    if (!"year" %in% names(data)) {
      wdj_abort(c(
        "{.code by_year = TRUE} needs a {.field year} column.",
        "i" = "A cross-section has one table to give; drop {.arg by_year}."
      ))
    }
    data <- tibble::as_tibble(sf_drop(data))
    yrs <- sort(unique(stats::na.omit(data$year)))
    out <- lapply(yrs, function(y) {
      one <- data[!is.na(data$year) & data$year == y, , drop = FALSE]
      one$year <- NULL
      r <- correlate_indicators(one, ..., method = method, min_n = min_n,
                                weight = !!w_q)
      tibble::add_column(r, year = rep(y, nrow(r)), .before = 1L)
    })
    if (!length(out)) {
      return(tibble::tibble(year = data$year[0], var_x = character(),
                            var_y = character(), r = numeric(),
                            n = integer()))
    }
    return(dplyr::bind_rows(out))
  }
  data <- tibble::as_tibble(data)
  # One row per country. Gating on `group` only caught polygon frames; an sf
  # frame has no `group` column yet still repeats divided countries (Cyprus at
  # 110m), which inflated the reported `n` -- the very number this function
  # exists to keep honest. Through the shared helper rather than a bare
  # distinct(): that also reports a panel, which collapsed here to one arbitrary
  # year while `n` went on looking perfectly reasonable.
  data <- distinct_countries(data)
  sel <- rlang::enquos(...)
  if (length(sel)) {
    # tidyselect raises its own vctrs_error_subscript_oob for a column that
    # does not exist -- "Can't select columns that don't exist" -- which was the
    # last unclassed error at this boundary: every sibling verb goes through
    # check_cols() and says `Column "x" not found in `data``. The selection
    # here is a full tidyselect expression (starts_with(), where(), ranges), so
    # it cannot be pre-checked by name; catch the failure and word it the same
    # way, keeping tidyselect's own text for anything that is not a plain
    # missing name.
    vals <- tryCatch(dplyr::select(data, !!!sel), error = function(e) {
      miss <- tryCatch(as.character(e$i), error = function(z) character(0))
      miss <- miss[!is.na(miss) & nzchar(miss)]
      if (length(miss)) {
        wdj_abort(
          "Column{cli::qty(length(miss))}{?s} {.val {miss}} not found in {.arg data}.",
          call = verb_env())
      }
      wdj_abort(c("Could not select the indicator columns from {.arg data}.",
                  "x" = "{conditionMessage(e)}"), call = verb_env())
    })
  } else {
    num <- names(data)[vapply(data, is.numeric, logical(1))]
    keep <- setdiff(num, c("year", "long", "lat", "group", "order",
                           "centroid_lon", "centroid_lat", "row", "col",
                           w_name, grep("_year$", num, value = TRUE)))
    vals <- data[, keep, drop = FALSE]
  }
  bad <- names(vals)[!vapply(vals, is.numeric, logical(1))]
  if (length(bad)) {
    wdj_abort("Column{cli::qty(length(bad))}{?s} {.val {bad}} {?is/are} not numeric.")
  }
  if (ncol(vals) < 2L) {
    wdj_abort("Need at least two numeric indicator columns to correlate.")
  }
  nms <- names(vals)
  pairs <- utils::combn(nms, 2, simplify = FALSE)
  w <- if (!is.null(w_name)) data[[w_name]]
  out <- lapply(pairs, function(p) {
    x <- vals[[p[1]]]; y <- vals[[p[2]]]
    ok <- is.finite(x) & is.finite(y)
    if (!is.null(w)) ok <- ok & is.finite(w) & w > 0
    n <- sum(ok)
    r <- if (n >= min_n) {
      if (is.null(w)) {
        suppressWarnings(stats::cor(x[ok], y[ok], method = method))
      } else {
        weighted_cor(x[ok], y[ok], w[ok], method)
      }
    } else {
      NA_real_
    }
    tibble::tibble(var_x = p[1], var_y = p[2], r = r, n = n)
  })
  out <- dplyr::bind_rows(out)
  out[order(-abs(out$r), na.last = TRUE), ]
}

# Weighted Pearson correlation, or Spearman as the weighted Pearson of the
# ranks. A constant variable has no correlation to give, as with cor(), which
# returns NA there too.
weighted_cor <- function(x, y, w, method = "pearson") {
  if (identical(method, "spearman")) {
    x <- rank(x)
    y <- rank(y)
  }
  w <- w / sum(w)
  dx <- x - sum(w * x)
  dy <- y - sum(w * y)
  vx <- sum(w * dx^2)
  vy <- sum(w * dy^2)
  if (!(vx > 0) || !(vy > 0)) return(NA_real_)
  sum(w * dx * dy) / sqrt(vx * vy)
}

#' Panel lag / difference by country
#'
#' The two panel primitives everyone hand-rolls (and gets subtly wrong when the
#' frame isn't sorted): the value `n` years back, and the change since then --
#' grouped by `iso3c`, ordered by `year`, so country A's 1960 never leaks into
#' country B's first row.
#'
#' @param data A panel with `iso3c` and `year`.
#' @param value The value column (unquoted).
#' @param n Number of years (or, with `by = "row"`, observations) to lag /
#'   difference over (default `1`).
#' @param suffix Suffix for the new column. Defaults to `"_lag"` / `"_diff"`
#'   (with `n` appended when `n > 1`, e.g. `"_lag5"`).
#' @param by How "earlier" is found. `"year"` (default) takes the value `n`
#'   years earlier for the same country, and `NA` where that year is absent,
#'   so a gap in the panel can never pass for a one-year change. `"row"` takes
#'   the previous observation, whatever its year -- the 3.0.0 behaviour, for a
#'   panel that is irregular by design -- and warns when the years are not
#'   consecutive. A period column whose labels are not years (`"pre-war"`)
#'   needs `"row"`.
#'
#' @return `data` with the lagged / differenced column added. Rows come back
#'   sorted by `iso3c` then `year`: the calculation reads each country's series
#'   in time order, so a row-aligned vector held alongside `data` will no
#'   longer line up.
#' @export
#' @examples
#' df <- data.frame(iso3c = "USA", year = 2000:2003, gdp = c(100, 110, 121, 133))
#' lag_by_country(df, gdp)
#' diff_by_country(df, gdp)
lag_by_country <- function(data, value, n = 1, suffix = NULL,
                           by = c("year", "row")) {
  by <- rlang::arg_match(by)
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  check_panel_cols(data, val_name)
  check_number(n, "n", lo = 1, hi = .Machine$integer.max)
  n <- as.integer(n)
  if (!is.null(suffix)) check_string(suffix, "suffix")
  new_col <- paste0(val_name, suffix %||% paste0("_lag", if (n > 1L) n else ""))
  if (identical(by, "row")) warn_irregular_years(data, "the lag") else
    year_number(data$year)
  warn_overwrite(data, new_col)
  out <- data %>%
    group_by_unit() %>%
    dplyr::arrange(year_sort_key(.data$year), .by_group = TRUE)
  out <- if (identical(by, "year")) {
    out[[new_col]] <- lag_by_year(out, val_name, n)
    out
  } else {
    dplyr::mutate(out, "{new_col}" := dplyr::lag(.data[[val_name]], n = n))
  }
  out <- wdj_return_frame(na_where_no_year(out, new_col))
  warn_all_na_result(out, val_name, new_col,
                     "A lag of {n} needs {n + 1} years for the same country.")
  out
}

#' @rdname lag_by_country
#' @export
diff_by_country <- function(data, value, n = 1, suffix = NULL,
                            by = c("year", "row")) {
  by <- rlang::arg_match(by)
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  check_panel_cols(data, val_name)
  check_numeric_col(data, val_name)
  check_number(n, "n", lo = 1, hi = .Machine$integer.max)
  n <- as.integer(n)
  if (!is.null(suffix)) check_string(suffix, "suffix")
  new_col <- paste0(val_name, suffix %||% paste0("_diff", if (n > 1L) n else ""))
  if (identical(by, "row")) warn_irregular_years(data, "the difference") else
    year_number(data$year)
  warn_overwrite(data, new_col)
  out <- data %>%
    group_by_unit() %>%
    dplyr::arrange(year_sort_key(.data$year), .by_group = TRUE)
  out <- if (identical(by, "year")) {
    out[[new_col]] <- out[[val_name]] - lag_by_year(out, val_name, n)
    out
  } else {
    dplyr::mutate(
      out,
      "{new_col}" := .data[[val_name]] - dplyr::lag(.data[[val_name]], n = n)
    )
  }
  out <- wdj_return_frame(na_where_no_year(out, new_col))
  warn_all_na_result(out, val_name, new_col,
                     "A difference over {n} year{?s} needs {n + 1} years for
                      the same country.")
  out
}

# The value `n` years earlier for the same unit, matched on the year itself,
# so a missing year gives NA rather than the row before it. 3.0.0 lagged by
# row and warned when the years were not consecutive, because switching would
# have changed results for everyone relying on it; a major version is the
# place to make that switch.
lag_by_year <- function(data, val_name, n) {
  yr <- year_number(data$year)
  uk <- unit_key(data)
  key <- paste(uk, yr)
  hit <- match(paste(uk, yr - n), key)
  hit[is.na(yr)] <- NA_integer_
  data[[val_name]][hit]
}

# Years as numbers, for arithmetic on them: a Date's calendar year, a factor's
# or a string's labels. A label that is not a year ("pre-war") cannot be
# counted back from, so that is refused, pointing at the row-keyed lag.
year_number <- function(x, call = rlang::caller_env()) {
  if (inherits(x, "Date")) return(as.integer(format(x, "%Y")))
  if (is.numeric(x)) return(as.numeric(x))
  lab <- as.character(x)
  out <- suppressWarnings(as.numeric(lab))
  bad <- unique(lab[!is.na(lab) & is.na(out)])
  if (length(bad)) {
    wdj_abort(c(
      "{.field year} has labels that are not years, so there is no year
       {.code n} earlier to look up:",
      "*" = "{.val {utils::head(bad, 6)}}",
      "i" = 'Use {.code by = "row"} to compare each row with the previous one.'
    ), class = "countryatlas_year_not_numeric", call = call)
  }
  out
}

# The units with no usable base-year value, one label per unit, for the
# warning index_to() and deflate() give. Keyed on unit_key(), the key the
# rebasing itself groups on, rather than on iso3c: group_by(iso3c) puts
# every unresolved row in one NA group, so two unidentified countries were
# reported as "1 country ... NA" while both came back all NA.
units_without_base <- function(data, col, base_year) {
  hit <- !is.na(data$year) & data$year == base_year &
    is.finite(data[[col]]) & data[[col]] != 0
  uk <- unit_key(data)
  has <- vapply(split(hit, uk), any, logical(1))
  miss <- names(has)[!has]
  unit_label(data)[match(miss, uk)]
}

# Shared validation for the panel helpers.
check_panel_cols <- function(data, val_name, call = rlang::caller_env()) {
  if (!all(c("iso3c", "year") %in% names(data))) {
    wdj_abort("{.arg data} must have {.field iso3c} and {.field year} columns.",
              call = call)
  }
  if (!val_name %in% names(data)) {
    wdj_abort("Column {.val {val_name}} not found in {.arg data}.", call = call)
  }
  # This helper validates columns itself rather than calling check_cols(), so
  # the duplicate-name guard has to be repeated here or to_ppp() and deflate()
  # slip past it.
  check_dup_cols(data, call = call)
  check_panel_unique(data, call = call)
  invisible(TRUE)
}

# A repeated country-year is malformed panel data, and every verb that reads
# neighbouring rows is wrong on it: with France's 2019 present twice,
# lag_by_country() lagged 2020 against the duplicate rather than the real 2019,
# and diff_by_country() and growth_rate() turned that into confident nonsense --
# 979, and 4895% growth -- with nothing to say the input was malformed. Cheap to
# detect, and invisible in the output. Separate from check_panel_cols() because
# complete_years() validates its `value` argument differently but needs this.
# `why` because the consequence differs by verb: the lag/diff/growth family
# reads neighbouring rows, while rank_countries() and share_of_world() instead
# aggregate across them. Naming the wrong consequence is its own small
# dishonesty, so each caller supplies its own.
check_panel_unique <- function(data, call = rlang::caller_env(),
                               why = "These verbs read neighbouring rows, so a
                                      repeat makes the lag, difference and
                                      growth around it wrong.") {
  # Before the keying below, which pastes columns together: a duplicated name
  # makes every by-name reference ambiguous, and share_of_world() and
  # rank_countries() reach this validator before they touch the frame, so
  # dplyr's "Can't transform a data frame with duplicate names" was the first
  # thing the caller saw.
  check_dup_cols(data, call = call)
  # Key on whichever columns are actually there. rank_countries() and
  # share_of_world() take a cross-section as readily as a panel --
  # world_snapshot$countries has no year column at all -- and reaching for
  # data$year there warned "Unknown or uninitialised column" on every correct
  # call. Skipping year-less frames entirely was the wrong repair: a
  # cross-section is keyed on the country alone, so iso3c twice is exactly the
  # repeat this check exists to catch. What must not happen is keying a panel
  # on iso3c alone -- paste(iso3c, NULL) collapses to that, which would have
  # called two years of one country a repeat.
  if (!"iso3c" %in% names(data)) return(invisible(NULL))
  panel <- "year" %in% names(data)
  # unit_key(), not iso3c: the verbs that call this group by the unit key, so
  # uniqueness has to be judged on the same key. Keying on iso3c reported two
  # *different* blank-coded rows in one year as a duplicated country-year.
  # Unidentifiable rows get a key of their own, so they can never collide --
  # which is right, because nothing says they are the same country.
  uk <- unit_key(data)
  ok <- if (panel) !is.na(data$year) else rep(TRUE, length(uk))
  key <- (if (panel) paste(uk, data$year) else uk)[ok]
  dupes <- unique(key[duplicated(key)])
  if (length(dupes)) {
    wdj_warn(c(
      if (panel) {
        "{.arg data} has {length(dupes)} repeated country-year{?s}:"
      } else {
        "{.arg data} has {length(dupes)} repeated countr{?y/ies}:"
      },
      "*" = "{.val {utils::head(dupes, 8)}}",
      "i" = why
    ), call = call)
  }
  invisible(NULL)
}

# NA is already handled by scale() itself; an infinity is not, and it poisons
# the mean and the SD for the whole vector. NA rather than NaN, and per group,
# so `within = ` still scores the groups that are fine.
zscore_finite <- function(x) {
  if (any(is.infinite(x))) return(rep(NA_real_, length(x)))
  as.numeric(scale(x))
}

# The sibling of check_panel_unique(): that one catches "the same year twice",
# this one catches "the years are not one apart". Both make a row-based lag
# mean something other than what the column name says. On a panel of 2000,
# 2002, 2005, growth_rate(type = "yoy") reported 27.3% for 2005 -- the change
# since 2002, three years earlier, in a column the docs call year-on-year and
# the argument calls "yoy". The number is right for the rows it read; the label
# is what misleads. Warn rather than change the arithmetic: a quinquennial
# panel is a legitimate design, and silently switching to a year-keyed lag
# would alter results for everyone already relying on the row-based one.
warn_irregular_years <- function(data, what, call = rlang::caller_env()) {
  if (!all(c("iso3c", "year") %in% names(data))) return(invisible(NULL))
  # year_sort_key(), not as.numeric(): as.numeric() on a FACTOR year returns
  # level indices, so this read gaps between level positions and would report a
  # perfectly regular annual panel as irregular.
  yr <- suppressWarnings(as.numeric(year_sort_key(data$year)))
  # unit_key() for the same reason as check_panel_unique() above: keying on
  # iso3c called four single-year unidentified rows one country and reported
  # the gaps between them, though the verb groups them as four units with no
  # gaps at all.
  uk <- unit_key(data)
  ok <- !is.na(yr)
  if (sum(ok) < 2L) return(invisible(NULL))
  iso <- uk[ok]
  yr <- yr[ok]
  o <- order(iso, yr)
  iso <- iso[o]; yr <- yr[o]
  # Within a country only: the first row of each country has no predecessor.
  step <- diff(yr)
  same <- iso[-1] == iso[-length(iso)]
  # step > 1, not step != 1: after sorting, a step of 0 is a repeated
  # country-year, not a gap, and check_panel_unique() already reports it by
  # name. Testing for != 1 made every duplicate warn twice, once accurately
  # and once claiming a gap that is not there.
  bad <- same & step > 1
  if (!any(bad)) return(invisible(NULL))
  who <- unique(iso[-1][bad])
  wdj_warn(c(
    "{length(who)} countr{?y/ies} ha{?s/ve} gaps in {.field year}, so {what}
     spans more than one year there:",
    "*" = "{.val {utils::head(who, 8)}}",
    "i" = "Each value is compared with the previous row, not the previous year.
           {.fn complete_years} inserts the missing years."
    # Classed so a caller who means to hand this verb a decadal or five-yearly
    # panel can suppress exactly this warning, as with the other conditions a
    # legitimate input can raise, rather than muffling every countryatlas
    # warning to silence it.
  ), call = call, class = "countryatlas_irregular_years")
  invisible(NULL)
}

#' Beta convergence (growth regression)
#'
#' Do poor countries grow faster than rich ones? The classic unconditional
#' beta-convergence test: each country's average log growth rate is regressed
#' on its log *initial* level. A significantly negative `beta` is convergence;
#' the implied convergence `speed` and `half_life` (years to close half the
#' gap) are derived from it.
#'
#' @param data A panel with `iso3c` and `year`.
#' @param value The value column (unquoted); must be positive (log scale).
#'
#' @return A one-row tibble: `beta`, `se`, `t_value`, `p_value`, `r_squared`,
#'   `n` (countries), `speed` (annual convergence rate) and `half_life`
#'   (years).
#'
#'   `speed` and `half_life` are `NA` in two cases: when `beta >= 0`, because
#'   there is no convergence to put a rate on; and when the panel's per-country
#'   spans are too heterogeneous for any single span to reconcile with the
#'   fitted slope, which is warned about. `beta` and its inference are
#'   unaffected in both -- only the annualised figures need one common span, so
#'   restrict the panel to a shared window if you need them. The fitted [stats::lm()] object is attached as the
#'   `"model"` attribute.
#' @export
#' @seealso [sigma_convergence()] for the dispersion-over-time counterpart.
#' @examples
#' set.seed(1)
#' start <- runif(20, 6, 11)                              # log initial level
#' growth <- 0.05 - 0.004 * start + rnorm(20, 0, 0.002)   # poorer grow faster
#' panel <- data.frame(
#'   iso3c = rep(sprintf("C%02d", 1:20), each = 2),
#'   year  = rep(c(2000L, 2020L), 20),
#'   gdp   = as.vector(rbind(exp(start), exp(start + growth * 20)))
#' )
#' beta_convergence(panel, gdp)
beta_convergence <- function(data, value) {
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  check_panel_cols(data, val_name)
  check_numeric_col(data, val_name)

  # A character year -- what read.csv() hands back for "2000" -- reached the
  # span arithmetic below as a string and died with base R's "non-numeric
  # argument to binary operator". complete_years() already states the
  # package's position on this shape; use the same guard so the message is the
  # same wherever a year has to be a number rather than a label.
  check_numeric_col(data, "year")
  # is.finite(), not !is.na(): Inf passes both the NA test and `> 0`, so an
  # infinite value survived into log() and lm() died with base R's "NA/NaN/Inf
  # in 'x'" -- an unclassed error naming nothing. gini() and theil() already
  # treat an infinity as unusable; this filter is where that belongs here,
  # alongside the NA and non-positive values it already drops.
  # !is.na(year) too: a row with no year sorts last, so it became the
  # country's "final" observation, y1 came out NA, and the `y1 > y0` filter
  # below then dropped the whole country: two perfectly good observations
  # lost to one stray row, and `n` quietly one smaller.
  per_country <- data %>%
    dplyr::filter(is.finite(.data[[val_name]]), .data[[val_name]] > 0,
                  !is.na(.data$year)) %>%
    group_by_unit() %>%
    dplyr::arrange(year_sort_key(.data$year), .by_group = TRUE) %>%
    dplyr::summarise(
      y0 = dplyr::first(.data$year),
      y1 = dplyr::last(.data$year),
      v0 = dplyr::first(.data[[val_name]]),
      v1 = dplyr::last(.data[[val_name]]),
      .groups = "drop"
    ) %>%
    dplyr::filter(.data$y1 > .data$y0)

  if (nrow(per_country) < 3L) {
    wdj_abort(c(
      "Not enough countries with two positive observations to run the regression.",
      "i" = "Got {nrow(per_country)}; need at least 3."
    ))
  }
  growth <- (log(per_country$v1) - log(per_country$v0)) /
    (per_country$y1 - per_country$y0)
  log_v0 <- log(per_country$v0)
  fit <- stats::lm(growth ~ log_v0)
  # One summary(), reused below: it was computed twice, and it is the call that
  # emits base R's "essentially perfect fit: summary may be unreliable" -- a
  # warning that named neither this verb nor the reason, and which reached the
  # caller verbatim from a panel whose growth is an exact linear function of
  # its initial level. Say it in the package's own voice after the fit.
  fit_summary <- lm_summary(fit)
  co <- fit_summary$coefficients
  # With no spread in the initial levels the predictor is constant, so lm()
  # returns an NA coefficient and summary() drops the row entirely -- which
  # surfaced as a bare "subscript out of bounds" from the lookup below.
  if (!"log_v0" %in% rownames(co)) {
    wdj_abort(c(
      "Cannot estimate a convergence rate: the initial levels have no spread.",
      "x" = "Every country starts at the same value of {.field {val_name}}.",
      "i" = "Beta convergence regresses growth on the initial level, so that level has to vary across countries."
    ))
  }
  beta <- co["log_v0", "Estimate"]
  if (lm_perfect_fit(fit_summary)) {
    wdj_warn(c(
      "The regression fits {.field {val_name}} exactly, with no residual
       variance left over.",
      "x" = "{.field se}, {.field t_value} and {.field p_value} are computed
             from that zero variance, so they mean nothing here.",
      "i" = "{.field beta} is still the fitted slope. A real panel does not do
             this -- it happens when growth is constant across countries, or
             when the column was built from a formula rather than measured."
    ), class = "countryatlas_perfect_fit")
  }
  span <- mean(per_country$y1 - per_country$y0)
  # Implied annual convergence speed: beta = -(1 - exp(-lambda * T)) / T,
  # which inverts to lambda = -log(1 + beta * T) / T and so needs
  # 1 + beta * T > 0. That holds automatically when every country spans the
  # same T. It need not hold on an unbalanced panel: beta is fitted on growth
  # already annualised per country, so a mix of spans leaves the mean span
  # irreconcilable with the fitted slope, and log() of a negative is not a
  # speed. The guard was right; the silence was not. A panel with unmistakable
  # convergence -- beta -0.04, p ~ 1e-13, R2 0.96 -- handed back NA for the two
  # most interpretable columns while the documentation said NA meant
  # beta >= 0, which it plainly was not.
  speed <- if (beta < 0 && (1 + beta * span) > 0) {
    -log(1 + beta * span) / span
  } else {
    if (beta < 0) {
      spans <- per_country$y1 - per_country$y0
      wdj_warn(c(
        "Cannot convert {.field beta} into an annual {.field speed}.",
        "x" = "The countries span {min(spans)} to {max(spans)} years, and no
               single span reconciles with the fitted slope.",
        "i" = "{.field beta}, its {.field p_value} and {.field r_squared} are
               unaffected -- only the annualised {.field speed} and
               {.field half_life} need one span. Restrict the panel to a
               common window for those."
      ), class = "countryatlas_no_speed")
    }
    NA_real_
  }
  out <- tibble::tibble(
    beta = beta,
    se = co["log_v0", "Std. Error"],
    t_value = co["log_v0", "t value"],
    p_value = co["log_v0", "Pr(>|t|)"],
    r_squared = fit_summary$r.squared,
    n = nrow(per_country),
    speed = speed,
    half_life = if (is.na(speed)) NA_real_ else log(2) / speed
  )
  attr(out, "model") <- fit
  out
}

#' Sigma convergence (dispersion over time)
#'
#' Is the cross-country distribution actually narrowing? Reports the dispersion
#' of a (positive) indicator across countries for every year of a panel --
#' falling dispersion is sigma convergence. The natural companion to
#' [beta_convergence()]: beta convergence is necessary but not sufficient for
#' sigma convergence.
#'
#' @param data A panel with `iso3c` and `year`.
#' @param value The value column (unquoted).
#' @param measure `"sd_log"` (default; standard deviation of log values, the
#'   standard choice) or `"cv"` (coefficient of variation).
#'
#' @return A tibble with one row per year: `year`, `n` (countries with
#'   positive values) and `sigma`.
#' @export
#' @seealso [beta_convergence()] for the growth-regression counterpart.
#' @examples
#' df <- data.frame(
#'   iso3c = rep(c("A", "B", "C"), 2),
#'   year = rep(c(2000L, 2010L), each = 3),
#'   gdp = c(1, 10, 100, 2, 11, 60)   # dispersion falls
#' )
#' sigma_convergence(df, gdp)
sigma_convergence <- function(data, value, measure = c("sd_log", "cv")) {
  measure <- rlang::arg_match(measure)
  val_name <- quo_arg_name(rlang::enquo(value), "value")
  check_panel_cols(data, val_name)
  check_numeric_col(data, val_name)
  # The positive-value filter is documented (`n` counts what survived), but two
  # of its outcomes were not: an all-non-positive column came back as a 0-row
  # tibble, and a year with one country got sigma = NA from sd() -- both in
  # silence, so an empty or blank convergence series looked like a result.
  # is.finite(), not !is.na(): Inf satisfies both the NA test and `> 0`, so an
  # infinity survived into sd(log(x)) and that year's sigma came back NaN in
  # silence, next to perfectly good years. Same hole beta_convergence() had.
  # A row with no year has no year to be dispersed in: grouped as-is, it came
  # back as a `year = NA` row of its own, a phantom period in the series.
  keep <- data %>%
    dplyr::filter(is.finite(.data[[val_name]]), .data[[val_name]] > 0,
                  !is.na(.data$year))
  if (!nrow(keep)) {
    wdj_warn(c(
      "No positive {.field {val_name}} values, so there is no dispersion to
       measure.",
      "i" = "Sigma-convergence is computed on positive values only. Returning
             an empty result."
    ), class = "countryatlas_no_positive")
  }
  out <- keep %>%
    dplyr::group_by(.data$year) %>%
    dplyr::summarise(
      n = dplyr::n(),
      sigma = if (measure == "sd_log") {
        stats::sd(log(.data[[val_name]]))
      } else {
        stats::sd(.data[[val_name]]) / mean(.data[[val_name]])
      },
      .groups = "drop"
    ) %>%
    dplyr::arrange(year_sort_key(.data$year))
  thin <- out$year[out$n < 2L]
  if (length(thin)) {
    wdj_warn(c(
      "{length(thin)} year{?s} ha{?s/ve} fewer than two countries with a
       positive value, so {.field sigma} is undefined there.",
      "*" = "{.val {utils::head(thin, 8)}}",
      "i" = "Dispersion needs at least two values to compare."
    ), class = "countryatlas_thin_year")
  }
  out
}

#' Gini coefficient (population-weightable)
#'
#' The Gini index of inequality across countries, optionally weighted (weight
#' by population and the statistic describes inequality between *people*
#' assigned their country's mean, not between country units).
#'
#' @param x A numeric vector (e.g. GDP per capita by country).
#' @param weights Optional non-negative weights (e.g. population), either the
#'   same length as `x` or length 1. `NULL` (default) weights all values
#'   equally.
#' @param na.rm Whether to drop `NA` values (pairwise with their weight;
#'   default `TRUE`).
#'
#' @return A single number in `[0, 1]`: `0` is perfect equality.
#' @export
#' @seealso [theil()], which adds a between/within-group decomposition.
#' @examples
#' snap <- countryatlas::world_snapshot$countries
#' gini(snap$gdp_per_capita)                          # between countries
#' gini(snap$gdp_per_capita, weights = snap$population)  # between people
gini <- function(x, weights = NULL, na.rm = TRUE) {
  check_bool(na.rm, "na.rm")
  if (!is.numeric(x)) {
    wdj_abort("{.arg x} must be numeric, not {.obj_type_friendly {x}}.")
  }
  if (!is.null(weights)) {
    if (!is.numeric(weights)) {
      wdj_abort("{.arg weights} must be numeric, not {.obj_type_friendly {weights}}.")
    }
    check_along(weights, length(x), "weights")
  }
  w <- if (is.null(weights)) rep(1, length(x)) else rep_len(as.numeric(weights),
                                                            length(x))
  if (isTRUE(na.rm)) {
    ok <- !is.na(x) & !is.na(w)
    x <- x[ok]; w <- w[ok]
  }
  # Deliberately silent, both cases. The other undefined-index paths in this
  # file warn (zero weights, an all-zero total, infinities, negatives) because
  # each is data that *looks* usable and is not. These two are different:
  #
  #  - `na.rm = FALSE` returning NA when NA is present is the argument doing
  #    exactly what it documents, so warning would make a correct call speak;
  #  - an empty input has no other possible answer, and the caller can see the
  #    input was empty. world_table() and complete_years() already return
  #    early for a zero-row frame without a word, and that is the contract.
  #
  # A pre-release review proposed warning here for consistency with the other
  # paths; it does not survive the silence policy. Do not re-add it.
  if (length(x) == 0L || anyNA(x) || anyNA(w)) return(NA_real_)
  if (any(w < 0)) wdj_abort("{.arg weights} must be non-negative.")
  # Inf survives na.rm (it is not NA) and then poisons the mean, so the answer
  # came back as a silent NaN. Every other verb propagates an infinity visibly --
  # Inf in, Inf out -- but an inequality index has no such value to report, and
  # the package's convention is NA plus a word about why (as for zero weights).
  # is.infinite() rather than !is.finite(): NA/NaN are handled above.
  if (any(is.infinite(x)) || any(is.infinite(w))) {
    wdj_warn("{.arg x} has infinite values; Gini is undefined. Returning {.code NA}.")
    return(NA_real_)
  }
  if (any(x < 0)) { wdj_warn("{.arg x} has negative values; Gini needs x >= 0. Returning {.code NA}."); return(NA_real_) }
  sw <- sum(w)
  # The comment above says the convention is "NA plus a word about why (as for
  # zero weights)" -- but this line returned NA in silence for both cases, so
  # zero weights and an all-zero column came back indistinguishable from a
  # missing input. Say which it was. mu is computed after the sw check because
  # sum(w * x) / 0 is NaN, not an error.
  if (sw == 0) {
    wdj_warn(c("{.arg weights} sum to zero, so Gini is undefined.",
               "i" = "Returning {.code NA}."),
             class = "countryatlas_undefined_index")
    return(NA_real_)
  }
  mu <- sum(w * x) / sw
  if (mu <= 0) {
    wdj_warn(c("Every value is zero, so Gini is undefined.",
               "i" = "Gini measures how unequally a positive total is shared;
                      there is no total. Returning {.code NA}."),
             class = "countryatlas_undefined_index")
    return(NA_real_)
  }
  # Weighted mean absolute difference, sum_{i,j} w_i w_j |x_i - x_j|, computed
  # from the sorted cumulative sums. The direct pairwise form this replaces
  # built an n-by-n matrix via outer(): fine for the ~200 countries gini() is
  # written for, but it is exported and takes any numeric vector, and a
  # geometry-joined column (99,338 polygon rows) needs ~79 GB -- which killed
  # the R process outright, with no error to explain it. This form is O(n log n)
  # in time and O(n) in memory, and agrees with the pairwise version to
  # floating-point noise (ties, zero weights and single values included).
  o <- order(x)
  xs <- x[o]
  ws <- w[o]
  cw <- cumsum(ws)
  cwx <- cumsum(ws * xs)
  # Each i contributes w_i x_i * W_(<i) - w_i * sum_(j<i) w_j x_j. Writing that
  # with the inclusive cumulative sums leaves a +/- w_i^2 x_i pair that cancels,
  # so the self-terms need no separate correction.
  num <- 2 * sum(ws * (xs * cw - cwx))
  num / (2 * sw^2 * mu)
}

#' Inequality, every standard measure at once
#'
#' The usual inequality measures for one variable, in one tibble, so a report
#' does not rest on whichever index came to hand. Weight by population for
#' inequality between people rather than between countries.
#'
#' @param x A numeric vector, such as GDP per capita.
#' @param weights Optional non-negative weights (population), the same length
#'   as `x` or length 1.
#' @param measures Any of `"gini"`, `"theil_t"`, `"theil_l"` (the mean log
#'   deviation), `"atkinson"`, `"cv"` (the coefficient of variation),
#'   `"palma"` (the top 10%'s share over the bottom 40%'s) and `"p90_p10"`
#'   (the 90th percentile over the 10th). All by default.
#' @param epsilon The Atkinson index's inequality aversion (default `1`):
#'   larger values weigh the bottom of the distribution more.
#'
#' @return A tibble of `measure` and `value`, one row per measure, every one
#'   computed on the same values: the finite, positive values of `x` with a
#'   non-missing weight. The Theil and Atkinson indices need positive values,
#'   so a zero or negative value is dropped from all of them, with a warning
#'   (class `countryatlas_nonpositive_dropped`). A measure that is undefined
#'   on the data (too few values) is `NA`.
#'
#' @section Which inequality:
#' Milanovic (2005) separates three concepts. *Concept 1* is inequality between
#' countries as units, each counting once: `weights = NULL`. *Concept 2* weights
#' each country by its population but still gives everyone their country's
#' mean: `weights = population`. *Concept 3*, inequality between all the
#' world's people, needs each country's internal distribution, which a
#' country-level table does not have, so it is out of scope here; concept 2
#' understates it by exactly the within-country inequality it cannot see.
#'
#' @references
#' Atkinson, A. B. (1970). On the measurement of inequality. *Journal of
#' Economic Theory* 2(3), 244-263. \doi{10.1016/0022-0531(70)90039-6}
#'
#' Milanovic, B. (2005). *Worlds Apart: Measuring International and Global
#' Inequality*. Princeton University Press.
#'
#' Palma, J. G. (2011). Homogeneous middles vs. heterogeneous tails, and the
#' end of the "inverted-U". *Development and Change* 42(1), 87-153.
#' \doi{10.1111/j.1467-7660.2011.01694.x}
#' @seealso [gini()], [theil()], [sigma_convergence()]
#' @export
#' @examples
#' snap <- countryatlas::world_snapshot$countries
#' inequality(snap$gdp_per_capita)                            # concept 1
#' inequality(snap$gdp_per_capita, weights = snap$population) # concept 2
inequality <- function(x, weights = NULL,
                       measures = c("gini", "theil_t", "theil_l", "atkinson",
                                    "cv", "palma", "p90_p10"),
                       epsilon = 1) {
  if (!is.numeric(x)) {
    wdj_abort("{.arg x} must be numeric, not {.obj_type_friendly {x}}.")
  }
  measures <- rlang::arg_match(measures, multiple = TRUE)
  check_number(epsilon, "epsilon", lo = 0)
  if (!is.null(weights)) {
    if (!is.numeric(weights)) {
      wdj_abort("{.arg weights} must be numeric, not {.obj_type_friendly {weights}}.")
    }
    check_along(weights, length(x), "weights")
  }
  w <- if (is.null(weights)) rep(1, length(x)) else rep_len(as.numeric(weights), length(x))
  ok <- is.finite(x) & is.finite(w)
  x <- x[ok]
  w <- w[ok]
  if (any(w < 0)) wdj_abort("{.arg weights} must be non-negative.")
  # One sample for every measure. Each helper dropped what it could not use
  # on its own terms, under suppressWarnings(), so c(-1, 2, 3) gave Gini NA,
  # Theil and Atkinson on two values and the CV on all three, in one table
  # and without a word.
  pos <- x > 0
  if (!all(pos)) {
    wdj_warn(c(
      "Dropping {sum(!pos)} non-positive value{?s} of {.arg x}.",
      "i" = "The Theil and Atkinson indices need positive values, so every
             measure is computed on the same positive ones."
    ), class = "countryatlas_nonpositive_dropped")
    x <- x[pos]
    w <- w[pos]
  }
  value <- vapply(measures, function(m) {
    suppressWarnings(switch(m,
      gini = gini(x, w),
      theil_t = theil(x, w, type = "T"),
      theil_l = theil(x, w, type = "L"),
      atkinson = atkinson_index(x, w, epsilon),
      cv = {
        sw <- sum(w)
        mu <- if (sw > 0) sum(w * x) / sw else NA_real_
        if (!is.finite(mu) || mu == 0 || length(x) < 2L) NA_real_ else
          sqrt(sum(w * (x - mu)^2) / sw) / mu
      },
      palma = share_ratio(x, w, top = 0.1, bottom = 0.4),
      p90_p10 = {
        # Below two weighted values there is no spread to read off, as for the
        # CV, Atkinson and Palma; stats::approx() refused to interpolate one
        # point, so inequality(5) died instead of returning NA here.
        if (sum(w > 0) < 2L) NA_real_ else {
          q <- weighted_quantile(x, w, c(0.1, 0.9))
          if (is.finite(q[1]) && q[1] > 0) q[2] / q[1] else NA_real_
        }
      }))
  }, numeric(1))
  tibble::tibble(measure = measures, value = unname(value))
}

# Atkinson (1970): 1 minus the equally distributed equivalent income over the
# mean. Needs positive values.
atkinson_index <- function(x, w, epsilon) {
  keep <- x > 0 & w > 0
  x <- x[keep]
  w <- w[keep] / sum(w[keep])
  if (length(x) < 2L) return(NA_real_)
  mu <- sum(w * x)
  ede <- if (isTRUE(all.equal(epsilon, 1))) {
    exp(sum(w * log(x)))
  } else {
    sum(w * x^(1 - epsilon))^(1 / (1 - epsilon))
  }
  1 - ede / mu
}

# The weighted quantiles of `x`: the value below which a share `p` of the
# total weight lies, interpolated between neighbouring observations.
weighted_quantile <- function(x, w, p) {
  keep <- w > 0
  x <- x[keep]
  w <- w[keep]
  if (!length(x)) return(rep(NA_real_, length(p)))
  # One value is every quantile of itself; approx() needs two points.
  if (length(x) == 1L) return(rep(x, length(p)))
  o <- order(x)
  x <- x[o]
  w <- w[o]
  cw <- (cumsum(w) - w / 2) / sum(w)
  stats::approx(cw, x, xout = p, rule = 2, ties = "ordered")$y
}

# The share of the total held by the top `top` of the weight, over the share
# held by the bottom `bottom`: the Palma ratio for 0.1 and 0.4. Shares are
# read off the Lorenz curve, interpolated, so a country can be split between
# the groups.
share_ratio <- function(x, w, top, bottom) {
  keep <- w > 0 & x >= 0
  x <- x[keep]
  w <- w[keep]
  if (length(x) < 2L || sum(w * x) <= 0) return(NA_real_)
  o <- order(x)
  x <- x[o]
  w <- w[o]
  pw <- c(0, cumsum(w) / sum(w))
  px <- c(0, cumsum(w * x) / sum(w * x))
  lorenz <- function(q) stats::approx(pw, px, xout = q, ties = "ordered")$y
  low <- lorenz(bottom)
  high <- 1 - lorenz(1 - top)
  if (!is.finite(low) || low <= 0) return(NA_real_)
  high / low
}

#' Theil index, with between/within decomposition
#'
#' The Theil inequality indices -- less famous than Gini, but they decompose
#' *exactly* into a between-group and a within-group component, answering "how
#' much of world inequality is between continents vs within them?" in one
#' call. Weight by population to describe inequality between people rather
#' than between country units. `type = "T"` (default) is Theil's T, weighted
#' by income shares; `type = "L"` is Theil's L, the mean log deviation,
#' weighted by population shares, whose decomposition is path-independent.
#'
#' @param x A positive numeric vector (log scale; zero/negative values are
#'   dropped with a warning).
#' @param weights Optional non-negative weights (e.g. population), either the
#'   same length as `x` or length 1.
#' @param groups Optional grouping vector (e.g. continent), the same length as
#'   `x` (or length 1). When supplied, the decomposition is returned instead of
#'   the scalar. A row whose group is missing is dropped along with the rows
#'   whose value is missing, so the decomposition's `total` is computed over the
#'   grouped subset and can differ from the ungrouped `theil(x)`.
#' @param na.rm Whether to drop `NA` values (default `TRUE`).
#' @param type `"T"` (default) or `"L"`. T is \eqn{\sum_i s_i (x_i/\mu)
#'   \log(x_i/\mu)} with population shares \eqn{s_i}; L is \eqn{\sum_i s_i
#'   \log(\mu/x_i)}. Their decompositions differ: T's within-group term
#'   weights each group by its share of income, L's by its share of
#'   population, which is why L's between and within parts do not depend on
#'   the order in which they are taken out.
#'
#' @return Without `groups`: a single non-negative number (`0` = perfect
#'   equality). With `groups`: a tibble with components `"total"`,
#'   `"between"` and `"within"` (`total = between + within`) and each
#'   component's `share` of the total (`NA` when the total is `0`, i.e.
#'   perfect equality, and the shares are undefined).
#'
#'   When there is nothing to compute (no values left after `na.rm`, a zero
#'   total weight, an infinity in `x` or `weights`, or, with `na.rm = FALSE`, a
#'   missing value or group), the result is a single `NA` whatever `groups`
#'   says, so reach for the components only after checking `is.data.frame()`.
#' @export
#' @seealso [gini()] for the more familiar single-number summary, which does not
#'   decompose.
#' @examples
#' snap <- countryatlas::world_snapshot$countries
#' theil(snap$gdp_per_capita, weights = snap$population)
#' theil(snap$gdp_per_capita, weights = snap$population, groups = snap$continent)
theil <- function(x, weights = NULL, groups = NULL, na.rm = TRUE,
                  type = c("T", "L")) {
  type <- rlang::arg_match(type)
  check_bool(na.rm, "na.rm")
  if (!is.numeric(x)) {
    wdj_abort("{.arg x} must be numeric, not {.obj_type_friendly {x}}.")
  }
  if (!is.null(weights)) {
    if (!is.numeric(weights)) {
      wdj_abort("{.arg weights} must be numeric, not {.obj_type_friendly {weights}}.")
    }
    check_along(weights, length(x), "weights")
  }
  if (!is.null(groups)) check_along(groups, length(x), "groups")
  w <- if (is.null(weights)) rep(1, length(x)) else rep_len(as.numeric(weights),
                                                            length(x))
  g <- if (is.null(groups)) NULL else rep_len(as.character(groups), length(x))
  if (isTRUE(na.rm)) {
    ok <- !is.na(x) & !is.na(w) & (if (is.null(g)) TRUE else !is.na(g))
    x <- x[ok]; w <- w[ok]; g <- g[ok]
  }
  # See gini(): +Inf passes na.rm and the non-positive filter, then makes every
  # share Inf/Inf, so the total came back a silent NaN.
  if (any(is.infinite(x)) || any(is.infinite(w))) {
    wdj_warn("{.arg x} has infinite values; Theil is undefined. Returning {.code NA}.")
    return(NA_real_)
  }
  bad <- x <= 0
  if (any(bad, na.rm = TRUE)) {
    # sum(bad, na.rm = TRUE): `bad` is NA wherever x is, so under
    # na.rm = FALSE with both an NA and a non-positive value present the count
    # was NA -- the message read "Dropping NA non-positive values" and cli was
    # asked to pluralise on NA. Subsetting with `!bad` keeps NA rows out either
    # way, and the NA is reported by the anyNA() return below.
    wdj_warn("Dropping {sum(bad, na.rm = TRUE)} non-positive value{?s} (Theil needs x > 0).")
    x <- x[!bad & !is.na(bad)]; w <- w[!bad & !is.na(bad)]; g <- g[!bad & !is.na(bad)]
  }
  # Deliberately silent, both cases. The other undefined-index paths in this
  # file warn (zero weights, an all-zero total, infinities, negatives) because
  # each is data that *looks* usable and is not. These two are different:
  #
  #  - `na.rm = FALSE` returning NA when NA is present is the argument doing
  #    exactly what it documents, so warning would make a correct call speak;
  #  - an empty input has no other possible answer, and the caller can see the
  #    input was empty. world_table() and complete_years() already return
  #    early for a zero-row frame without a word, and that is the contract.
  #
  # A pre-release review proposed warning here for consistency with the other
  # paths; it does not survive the silence policy. Do not re-add it.
  #
  # A missing *group* is the same case. na.rm = TRUE drops those rows; with
  # na.rm = FALSE they stayed in `total` while split() below left them out of
  # both components, so total no longer equalled between + within: the
  # exact decomposition this function exists for, silently broken (the
  # shares summed to 0.49 on a four-row example).
  if (length(x) == 0L || anyNA(x) || anyNA(w) || (!is.null(g) && anyNA(g))) {
    return(NA_real_)
  }
  if (any(w < 0)) wdj_abort("{.arg weights} must be non-negative.")
  sw <- sum(w)
  # All-zero weights leave every share 0/0; NA is the honest answer (gini()
  # guards the same way).
  if (sw == 0) {
    wdj_warn(c("{.arg weights} sum to zero, so Theil is undefined.",
               "i" = "Returning {.code NA}."),
             class = "countryatlas_undefined_index")
    return(NA_real_)
  }
  mu <- sum(w * x) / sw
  theil_t <- if (identical(type, "T")) {
    function(x, w, sw, mu) sum((w / sw) * (x / mu) * log(x / mu))
  } else {
    function(x, w, sw, mu) sum((w / sw) * log(mu / x))
  }
  total <- theil_t(x, w, sw, mu)
  if (is.null(g)) return(total)

  parts <- lapply(split(seq_along(x), g), function(i) {
    swg <- sum(w[i])
    # A group whose weights sum to zero has no share of the population, so its
    # contribution to both components is exactly zero -- and its observations
    # already contribute nothing to `total`, so the decomposition identity
    # stays exact. The sw == 0 guard above does not cover this: there the whole
    # index is undefined, here only one group is empty and the answer is well
    # defined. Without this, mug was 0/0 = NaN and poisoned `between` AND
    # `within`, so a perfectly good `total` came back beside two NaNs, with no
    # warning to say which group did it.
    if (swg == 0) return(tibble::tibble(between = 0, within = 0))
    mug <- sum(w[i] * x[i]) / swg
    if (identical(type, "L")) {
      return(tibble::tibble(
        between = (swg / sw) * log(mu / mug),
        within = (swg / sw) * theil_t(x[i], w[i], swg, mug)))
    }
    tibble::tibble(
      between = (swg / sw) * (mug / mu) * log(mug / mu),
      within = (swg / sw) * (mug / mu) * theil_t(x[i], w[i], swg, mug)
    )
  })
  parts <- dplyr::bind_rows(parts)
  between <- sum(parts$between)
  within <- sum(parts$within)
  # Perfect equality gives total == 0, and 0/0 shares are undefined, not NaN.
  share <- if (total == 0) c(NA_real_, NA_real_, NA_real_) else
    c(1, between / total, within / total)
  tibble::tibble(
    component = c("total", "between", "within"),
    value = c(total, between, within),
    share = share
  )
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
