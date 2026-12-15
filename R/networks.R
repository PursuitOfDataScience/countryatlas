# Flows, networks and relational data ---------------------------------------------
#
# flow_map() draws origin-destination arcs, which is the picture. What was
# missing is everything you do with an OD table *before* you draw it: put it in
# matrix form, describe it as a network, or show it as a grid of small maps
# instead of a plate of spaghetti. Bilateral data is the natural next thing to
# hang off the ISO spine, because reconciling two country columns instead of one
# is exactly twice the problem the package already solves.

#' An origin-destination table as a matrix
#'
#' `r lifecycle::badge("stable")`
#' Reshape a long bilateral table (trade, migration, flights, remittances) into
#' a square origin x destination matrix on the ISO spine, with both country
#' columns standardised. The natural input to a network analysis, and to
#' [country_weights()]`(type = "custom")` -- which is how "countries near each
#' other in trade space" becomes a spatial weights object.
#'
#' @param data An OD table.
#' @param from,to The origin and destination country columns (unquoted).
#' @param weight The flow column (unquoted). If omitted, every pair counts as 1.
#' @param origin How to read `from`/`to` (default `"country.name"`).
#' @param symmetric If `TRUE`, add the transpose so the matrix is undirected
#'   (default `FALSE`).
#' @param fill Value for pairs with no flow (default `0`).
#'
#' @return A square numeric matrix with `iso3c` row and column names. Rows are
#'   origins, columns destinations.
#'
#' @seealso [country_network()], [flow_map()], [country_weights()]
#' @export
#' @examples
#' od <- data.frame(
#'   from = c("China", "China", "Germany", "USA"),
#'   to   = c("USA", "Germany", "France", "Mexico"),
#'   value = c(500, 100, 80, 300)
#' )
#' flow_matrix(od, from, to, value)
flow_matrix <- function(data, from, to, weight = NULL,
                        origin = "country.name", symmetric = FALSE,
                        fill = 0) {
  from_name <- quo_arg_name(rlang::enquo(from), "from")
  to_name <- quo_arg_name(rlang::enquo(to), "to")
  weight_q <- rlang::enquo(weight)
  check_bool(symmetric, "symmetric")
  check_number(fill, "fill")
  check_cols(data, c(from_name, to_name))

  a <- wdj_to_iso3c(data[[from_name]], origin = origin)
  b <- wdj_to_iso3c(data[[to_name]], origin = origin)
  w <- if (rlang::quo_is_null(weight_q)) {
    rep(1, nrow(data))
  } else {
    wn <- quo_arg_name(weight_q, "weight")
    check_cols(data, wn)
    check_numeric_col(data, wn)
    data[[wn]]
  }
  # Two different reasons a row drops out, and they need different advice:
  # an endpoint that did not resolve is a country-matching problem, a
  # non-finite weight is a data problem. Reporting both as "an endpoint did not
  # resolve" sent the reader to check `origin` when the countries were fine --
  # and printed an empty bullet list, because there were no unresolved names to
  # name.
  bad_end <- is.na(a) | is.na(b)
  bad_w <- !bad_end & !is.finite(w)
  keep <- !bad_end & !bad_w
  if (any(bad_end)) {
    miss <- unique(c(as.character(data[[from_name]])[is.na(a)],
                     as.character(data[[to_name]])[is.na(b)]))
    miss <- miss[!is.na(miss)]
    wdj_warn(c(
      "{sum(bad_end)} flow{?s} dropped: an endpoint did not resolve to a country.",
      "*" = "{.val {utils::head(miss, 8)}}",
      "i" = "Check {.arg origin}; iso3c codes need {.code origin = 'iso3c'}."
    ), class = "countryatlas_flow_dropped")
  }
  if (any(bad_w)) {
    wdj_warn(c(
      "{sum(bad_w)} flow{?s} dropped: the weight is missing or infinite.",
      "i" = "Both endpoints resolved; it is {.field {rlang::as_name(weight_q)}}
             that is unusable."
    ), class = "countryatlas_flow_dropped")
  }
  a <- a[keep]; b <- b[keep]; w <- w[keep]
  if (!length(a)) {
    wdj_abort(c(
      "No usable flows left.",
      "x" = if (any(bad_w) && !any(bad_end))
        "Every row had a missing or infinite weight."
      else if (any(bad_end) && !any(bad_w))
        "No row had both endpoints resolve to a country."
      else "Every row was dropped for an unresolved endpoint or an unusable weight."
    ))
  }

  iso <- sort(unique(c(a, b)))
  m <- matrix(0, length(iso), length(iso), dimnames = list(iso, iso))
  seen <- matrix(FALSE, length(iso), length(iso), dimnames = list(iso, iso))
  # Accumulate rather than assign: a real OD table repeats a pair across
  # commodities, months or modes, and overwriting would silently keep only the
  # last row of each pair. Accumulate into zero, not into `fill`: `fill` is
  # documented as the value for pairs with *no* flow, but starting the matrix
  # at it added it to every observed pair too, so fill = -1 turned a flow of 10
  # into 9. Track which cells a flow actually reached and fill only the rest.
  for (i in seq_along(a)) {
    m[a[i], b[i]] <- m[a[i], b[i]] + w[i]
    seen[a[i], b[i]] <- TRUE
  }
  if (symmetric) {
    m <- m + t(m)
    diag(m) <- diag(m) / 2
    seen <- seen | t(seen)
  }
  if (!isTRUE(all.equal(fill, 0))) m[!seen] <- fill
  m
}

#' Describe an origin-destination table as a network
#'
#' `r lifecycle::badge("stable")`
#' Node- and edge-level summaries of a bilateral flow table: who sends, who
#' receives, who is central. No `igraph` required -- at country scale the dense
#' arithmetic is trivial.
#'
#' @inheritParams flow_matrix
#' @param top_n How many edges to return in the `edges` element (default `20`,
#'   largest first). `Inf` for all.
#'
#' @return A list of two tibbles:
#'   * `nodes` -- `iso3c`, `country`, `out_flow`, `in_flow`, `net_flow`,
#'     `out_degree`, `in_degree` and `strength_share` (the country's share of
#'     all flow, in or out).
#'   * `edges` -- `from`, `to`, `weight`, `share` and `reciprocity` (the
#'     opposite flow as a proportion of this one; `NA` where there is none).
#'
#' @seealso [flow_matrix()], [od_map()], [flow_map()]
#' @export
#' @examples
#' od <- data.frame(
#'   from = c("China", "China", "Germany", "USA", "Mexico"),
#'   to   = c("USA", "Germany", "France", "Mexico", "USA"),
#'   value = c(500, 100, 80, 300, 320)
#' )
#' country_network(od, from, to, value)
country_network <- function(data, from, to, weight = NULL,
                            origin = "country.name", top_n = 20) {
  # Checked before the matrix is built, not after the edge list is sorted: this
  # was the one verb here that did its whole job and *then* rejected an
  # argument it could have rejected immediately. `top_n` only trims the result,
  # so nothing about the check needs the computation.
  top_n <- check_top_n(top_n)
  m <- flow_matrix(data, {{ from }}, {{ to }}, {{ weight }}, origin = origin)
  iso <- rownames(m)
  total <- sum(m)

  nodes <- tibble::tibble(
    iso3c = iso,
    country = suppressWarnings(convert_country(iso, origin = "iso3c",
                                               to = "country", warn = FALSE)),
    # unname(): rowSums() on a named matrix carries the dimnames into the
    # column, so every value came back as a named length-1 vector.
    out_flow = unname(rowSums(m)), in_flow = unname(colSums(m)),
    net_flow = unname(rowSums(m) - colSums(m)),
    out_degree = unname(rowSums(m > 0)), in_degree = unname(colSums(m > 0)),
    strength_share = if (total > 0) unname((rowSums(m) + colSums(m)) / (2 * total)) else NA_real_
  )
  nodes <- dplyr::arrange(nodes, dplyr::desc(.data$strength_share))

  idx <- which(m > 0, arr.ind = TRUE)
  edges <- tibble::tibble(
    from = iso[idx[, 1]], to = iso[idx[, 2]],
    weight = m[idx],
    share = if (total > 0) m[idx] / total else NA_real_
  )
  back <- m[cbind(edges$to, edges$from)]
  edges$reciprocity <- ifelse(edges$weight > 0 & back > 0,
                              back / edges$weight, NA_real_)
  edges <- dplyr::arrange(edges, dplyr::desc(.data$weight))
  if (is.finite(top_n)) edges <- utils::head(edges, as.integer(top_n))
  list(nodes = nodes, edges = edges)
}

#' Origin-destination small multiples
#'
#' `r lifecycle::badge("stable")`
#' One small map per origin, each showing where that origin's flow goes. The
#' answer to the arc map's central problem: past a few dozen flows,
#' [flow_map()] is a plate of spaghetti and an OD map is legible.
#'
#' @inheritParams flow_matrix
#' @param origins Which origins to draw. A character vector of names or codes,
#'   or an integer giving how many of the largest to take (default `6`).
#'
#'   Note that this is **not** `origin`, which it sits next to: `origin` is the
#'   coding scheme `from`/`to` are written in, `origins` is which of them to
#'   put on the page. Confusing the two is diagnosed rather than left to fail
#'   further in.
#' @param direction `"out"` (default; one panel per origin, showing
#'   destinations) or `"in"` (one panel per destination, showing origins).
#' @param ... Passed to [world_map()].
#'
#' @return A faceted `ggplot` object.
#' @seealso [flow_map()], [country_network()], [facet_map()]
#' @export
#' @examples
#' \donttest{
#' od <- data.frame(
#'   from = rep(c("China", "Germany", "USA"), each = 3),
#'   to   = c("USA", "Japan", "Brazil", "France", "Italy", "Poland",
#'            "Mexico", "Canada", "Japan"),
#'   value = c(500, 200, 90, 80, 70, 60, 300, 280, 120)
#' )
#' od_map(od, from, to, value, origins = 3)
#' }
od_map <- function(data, from, to, weight = NULL, origin = "country.name",
                   origins = 6, direction = c("out", "in"), ...) {
  refuse_reserved_dots(rlang::list2(...), "legend", "od_map")
  # `origin` and `origins` are one letter apart and adjacent in the signature,
  # and they mean unrelated things: the coding scheme, and which origins to
  # draw. Both mix-ups used to fail somewhere else -- `origin = 3` inside
  # check_string() talking about a coding scheme, `origins = "iso3c"` inside
  # country-name matching -- so name the likely typo here instead.
  if (!is.character(origin)) {
    wdj_abort(c(
      "{.arg origin} is the coding scheme for {.arg from}/{.arg to}, not a
       count.",
      "x" = "Got {.obj_type_friendly {origin}}.",
      "i" = "Did you mean {.arg origins} -- how many origins to draw?"
    ))
  }
  if (is.character(origins) &&
        all(origins %in% c("iso3c", "iso2c", "country.name", "iso3n", "cowc",
                           "cown", "gwn", "eurostat", "wb"))) {
    wdj_abort(c(
      "{.arg origins} names which origins to draw, not how to read them.",
      "x" = "Got the coding scheme {.val {origins}}.",
      "i" = "Did you mean {.code origin = \"{origins[1]}\"}?"
    ))
  }
  direction <- rlang::arg_match(direction)
  m <- flow_matrix(data, {{ from }}, {{ to }}, {{ weight }}, origin = origin)
  if (identical(direction, "in")) m <- t(m)

  strength <- rowSums(m)
  named <- is.character(origins)
  panels <- if (named) {
    iso <- wdj_to_iso3c(origins, origin = origin)
    bad <- origins[is.na(iso)]
    if (length(bad)) {
      wdj_abort(c("{.arg origins} did not resolve: {.val {bad}}.",
                  "i" = "Check {.arg origin}."))
    }
    missing_iso <- setdiff(iso, rownames(m))
    if (length(missing_iso)) {
      wdj_abort("No flows for {.val {missing_iso}} in {.arg data}.")
    }
    # One panel per country: c("China", "China"), or a name and its code,
    # reached the panel labels twice and died on base R's "factor level [2] is
    # duplicated".
    unique(iso)
  } else {
    # hi: as.integer() below returns NA past 2^31-1, and min(NA, nrow(m))
    # then propagates it into seq_len().
    check_number(origins, "origins", lo = 1, hi = .Machine$integer.max)
    names(sort(strength, decreasing = TRUE))[seq_len(min(as.integer(origins),
                                                         nrow(m)))]
  }
  # A country can be in the matrix as a destination only, giving it zero
  # outflow and nothing to draw. Filtering the top-N list is just what "top N"
  # means, but dropping an origin the caller named by hand without saying so
  # left them counting panels to notice.
  dropped <- panels[strength[panels] <= 0]
  panels <- panels[strength[panels] > 0]
  if (named && length(dropped)) {
    wdj_warn(c(
      "Dropped {length(dropped)} named origin{?s} that send{?s/} no flow:
       {.val {dropped}}.",
      "i" = "They appear in {.arg data} only as destinations.
             {.code direction = \"in\"} maps what they receive instead."
    ))
  }
  if (!length(panels)) wdj_abort("None of the chosen origins send any flow.")

  lab <- suppressWarnings(convert_country(panels, origin = "iso3c",
                                          to = "country", warn = FALSE))
  lab[is.na(lab)] <- panels[is.na(lab)]
  # Each panel carries every country the basemap knows, not only the ones in
  # the OD table. Without this, attach_geometry() left every unmatched country
  # with an NA panel and ggplot2 drew an extra, empty facet for them.
  world_iso <- unique(stats::na.omit(
    world_geometry("countries", geometry = "polygon")$iso3c))
  # The basemap does not carry every code: Gibraltar has no polygon at 1:50m,
  # and the 3.0.0 basemap also lacked Hong Kong, Macao, Tuvalu and the British
  # Virgin Islands. A flow to one of them had nowhere to be drawn and vanished
  # from its panel -- China's largest destination, Hong Kong, simply absent
  # from China's map, with nothing said. Name them, as bubble_map() names the
  # countries it has no centroid for.
  sent <- m[panels, , drop = FALSE]
  undrawn <- setdiff(colnames(sent)[colSums(sent > 0) > 0], world_iso)
  if (length(undrawn)) {
    wdj_warn(c(
      "{length(undrawn)} countr{?y/ies} with flow {?has/have} no polygon on
       the basemap and {?is/are} not drawn:",
      "*" = "{.val {undrawn}}",
      "i" = "The flow is still in {.fn flow_matrix} and
             {.fn country_network}; only the map cannot show it."
    ), class = "countryatlas_no_geometry")
  }
  long <- dplyr::bind_rows(lapply(seq_along(panels), function(i) {
    row <- m[panels[i], ]
    flow <- unname(row[match(world_iso, names(row))])
    flow[!is.na(flow) & flow == 0] <- NA_real_
    tibble::tibble(iso3c = world_iso, .wdj_flow = flow,
                   .wdj_panel = factor(lab[i], levels = lab))
  }))

  # Land the basemap draws with no ISO code (Somaliland, ...) joins to no
  # panel, and ggplot2 gave it a facet of its own labelled NA. Draw it in every
  # panel, as no data.
  mapped <- spread_undated(attach_geometry(long, geometry = "polygon"),
                           ".wdj_panel")
  flow_sym <- rlang::sym(".wdj_flow")
  p <- world_map(mapped, !!flow_sym,
                 legend = if (identical(direction, "out")) "flow out" else "flow in",
                 ...) +
    ggplot2::facet_wrap(ggplot2::vars(.data$.wdj_panel))
  # `.wdj_flow` *is* the quantity drawn here -- there is no user column to
  # point at -- so only the coverage is restated, against the flow itself.
  restate_provenance(p, mapped, ".wdj_flow")
}
