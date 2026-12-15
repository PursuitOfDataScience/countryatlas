# Panel helpers: ranks, gaps, growth, rebasing and lags ------------------------

#' Add rank, percentile and z-score
#'
#' `r lifecycle::badge("stable")`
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
          quo_arg_name(within_q, "within", call = verb_env())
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
#' `r lifecycle::badge("stable")`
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
#' `r lifecycle::badge("stable")`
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
#' `r lifecycle::badge("stable")`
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

#' Panel lag / difference by country
#'
#' `r lifecycle::badge("stable")`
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
    ), class = "countryatlas_duplicate_rows", call = call)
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
