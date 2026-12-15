# Beta and sigma convergence ---------------------------------------------------

#' Beta convergence (growth regression)
#'
#' `r lifecycle::badge("stable")`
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
#' `r lifecycle::badge("stable")`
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
