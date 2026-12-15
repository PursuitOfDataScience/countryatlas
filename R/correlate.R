# Correlation between indicators -----------------------------------------------

#' Pairwise correlation of indicators on the spine
#'
#' `r lifecycle::badge("stable")`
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
