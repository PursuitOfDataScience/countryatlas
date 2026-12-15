# Inequality measures ----------------------------------------------------------

#' Gini coefficient (population-weightable)
#'
#' `r lifecycle::badge("stable")`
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
#' `r lifecycle::badge("stable")`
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
#' `r lifecycle::badge("stable")`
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
