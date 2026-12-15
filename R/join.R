# The join engine: user-facing joins -------------------------------------------

# Heuristic: find the most likely country column in a data frame.
detect_country_col <- function(data, call = rlang::caller_env()) {
  nms <- names(data)
  candidates <- c("country", "country_name", "countryname", "nation", "name",
                  "iso3c", "iso2c", "iso_a3", "iso", "region", "geo")
  # Some names say which scheme the column holds. Without this, a column named
  # `iso3c` was found by name and then read as a country *name*, so
  # join_world(tibble(iso3c = c("FRA", "JPN"))) -- the most natural call there
  # is -- warned and returned all NA. The guess is verified before it is used,
  # so a misnamed column still falls back to the default scheme.
  scheme_for <- c(iso3c = "iso3c", iso_a3 = "iso3c", iso = "iso3c",
                  iso2c = "iso2c")
  resolves <- function(col, org) {
    hits <- wdj_to_iso3c(as.character(col), origin = org)
    length(hits) && mean(!is.na(hits)) > 0.5
  }
  for (cand in candidates) {
    m <- nms[ascii_lower(nms) == cand]
    if (length(m)) {
      org <- unname(scheme_for[cand])
      if (!is.na(org) && resolves(data[[m[1]]], org)) {
        return(structure(m[1], origin = org))
      }
      return(m[1])
    }
  }
  # Otherwise the first character/factor column that mostly resolves to a
  # country. Both schemes have to be tried: countrycode's country.name regex
  # does not match most alpha-3 codes ("FRA" and "JPN" fail, "USA" happens to
  # match), so testing names alone rejected a column of the very codes this
  # function converts *to* -- unless it happened to be named `iso3c`.
  for (nm in nms) {
    col <- data[[nm]]
    if (is.character(col) || is.factor(col)) {
      col <- as.character(col)
      for (org in c("country.name", "iso3c")) {
        iso <- wdj_to_iso3c(col, origin = org)
        # Carry the scheme that worked back to the caller: detecting an alpha-3
        # column and then reading it as a country *name* matched nothing, which
        # is a worse outcome than not detecting it at all.
        if (mean(!is.na(iso)) > 0.5) return(structure(nm, origin = org))
      }
    }
  }
  wdj_abort(c(
    "Could not auto-detect a country column in {.arg data}.",
    "i" = "Pass {.arg country_col} explicitly."
  ), call = call)
}

#' One call: your data, on a map
#'
#' `r lifecycle::badge("stable")`
#' Auto-detects the country column, standardises it to ISO codes (via
#' [standardize_country()]), attaches geometry and returns a plot-ready frame --
#' the function that fulfils the package's promise for *your* own data. Pipe the
#' result straight into [world_map()].
#'
#' @param data A data frame keyed on country names or codes.
#' @param country_col The country column (unquoted). If omitted, it is
#'   auto-detected.
#' @param origin How to read `country_col` (any countrycode origin scheme).
#' @param geometry `"polygon"` (default), `"sf"` or `"none"`.
#' @param scale Natural Earth resolution for the `sf` backend. `"large"` needs the
#'   non-CRAN `rnaturalearthhires` package; see [world_geometry()].
#' @param region Optional region subset (see [world_geometry()]). Applied
#'   whichever `geometry` is used, including `"none"`; with `"none"` there is
#'   nothing to clip, so a bounding box is refused rather than ignored.
#' @param projection,recenter Projection, and optional central meridian, for
#'   the `sf` backend (see [world_map()] for the projections available).
#' @param warn Whether to report unmatched countries (default `TRUE`); also
#'   surfaces a [check_country_match()] summary.
#'
#' @return A plot-ready frame: polygon tibble, `sf` object, or (for
#'   `geometry = "none"`) the standardised table.
#' @export
#' @examples
#' rates <- data.frame(country = c("United States", "Brazil", "Kenya"),
#'                     vaccination_pct = c(0.7, 0.8, 0.6))
#' \donttest{
#' joined <- join_world(rates, country)
#' }
join_world <- function(data,
                       country_col = NULL,
                       origin = "country.name",
                       geometry = c("polygon", "sf", "none"),
                       scale = "small",
                       region = NULL,
                       projection = "equal_earth",
                       recenter = NULL,
                       warn = TRUE) {
  check_bool(warn, "warn")
  # "maps" is defunct (5.0.0); say so before anything is fetched.
  if (identical(geometry, "maps")) defunct_maps_geometry()
  geometry <- rlang::arg_match(geometry)
  col_q <- rlang::enquo(country_col)
  if (rlang::quo_is_null(col_q) || rlang::quo_is_missing(col_q)) {
    col_name <- detect_country_col(data)
    # Only when the caller left `origin` at its default: an explicit origin is
    # an instruction, not a hint.
    detected <- attr(col_name, "origin")
    if (missing(origin) && !is.null(detected)) origin <- detected
    col_name <- as.character(col_name)
  } else {
    col_name <- quo_arg_name(col_q, "country_col")
  }

  if (isTRUE(warn)) {
    report <- check_country_match(data[[col_name]], origin = origin, suggest = TRUE)
    n_miss <- sum(!report$matched)
    if (n_miss > 0L) {
      miss <- report$input[!report$matched]
      wdj_warn(c(
        "{n_miss} countr{?y/ies} in {.val {col_name}} could not be matched:",
        "*" = "{.val {miss}}",
        "i" = "See {.fn check_country_match} for suggestions."
      ))
    }
  }

  std <- standardize_country(data, !!rlang::sym(col_name), origin = origin,
                             warn = FALSE)
  # standardize_country() runs with warn = FALSE so the unmatched names are not
  # reported twice -- check_country_match() above already did -- but that also
  # switched off its warning about replacing a column the caller never asked
  # to have replaced: a user's own `region` ("North", "South") came back as
  # World Bank regions from join_world(), silently, while standardize_country()
  # on the same frame says so. Said here instead, and only where a value
  # actually changed: a frame that already carries the package's own
  # classifications, world_snapshot's included, loses nothing. The country
  # column itself counts -- detect_country_col() accepts one named `region`.
  if (isTRUE(warn)) {
    unasked <- intersect(c("iso2c", "continent", "region"), names(data))
    changed <- unasked[vapply(unasked, function(nm) {
      !identical(as.character(data[[nm]]), as.character(std[[nm]]))
    }, logical(1))]
    if (length(changed)) {
      wdj_warn(c(
        "Overwriting {length(changed)} column{?s} with the standardised
         classification{?s}: {.val {changed}}.",
        "i" = "{.fn join_world} adds {.code iso3c}, {.code iso2c},
               {.code continent} and {.code region}; rename
               {cli::qty(length(changed))}{?that column/those columns} first to
               keep {?it/them}."
      ), class = "countryatlas_unasked_overwrite")
    }
  }
  if (geometry == "none") {
    # Identical to the world_data() case: this branch returned before any of
    # the geometry arguments were applied, and `region` is documented as a
    # plain "region subset" rather than an sf-backend option -- so asking for
    # one region with geometry = "none" handed back every row.
    if (!is.null(region)) {
      iso <- resolve_region_codes(region)
      if (inherits(iso, "wdj_bbox")) {
        wdj_abort(c(
          "A bounding-box {.arg region} needs geometry to clip against.",
          "x" = 'There is nothing to clip when {.code geometry = "none"}.',
          "i" = 'Use {.code geometry = "sf"}, or select whole countries with a
                 continent, a group name or an {.field iso3c} vector.'
        ), class = "countryatlas_bbox_without_geometry")
      }
      if (!is.null(iso)) {
        std <- std[!is.na(std$iso3c) & std$iso3c %in% iso, , drop = FALSE]
      }
    }
    warn_scale_ignored(scale)
    warn_projection_ignored(projection, 'geometry = "none"')
    warn_recenter_ignored(recenter, 'geometry = "none"')
    return(std)
  }
  attach_geometry(std, by = "iso3c", geometry = geometry, scale = scale,
                  region = region, projection = projection, recenter = recenter)
}

#' Reconcile and join two messy country tables
#'
#' `r lifecycle::badge("stable")`
#' The generic two-table version of the package's whole reason for being: join
#' *any* two data frames that each key on country names or codes, by reconciling
#' both sides to `iso3c` first. Tables keyed on `"Czech Republic"` vs
#' `"Czechia"`, or `"South Korea"` vs `"Korea, Rep."`, just work.
#'
#' @param x,y Data frames to join.
#' @param by_x,by_y The country columns in `x` and `y` (unquoted).
#' @param origin_x,origin_y How to read each key (countrycode origin schemes).
#' @param type Join type: `"left"` (default), `"inner"` or `"full"`.
#' @param suffix Suffix for clashing non-key columns (default
#'   `c(".x", ".y")`).
#'
#' @param key Which code system to join on. `"iso3c"` (default) is the
#'   package's spine and the right choice for anything contemporary.
#'   `"cowc"`/`"cown"` (Correlates of War) and `"gwn"` (Gleditsch-Ward) are the
#'   alternate spines historical work needs -- see the section below.
#' @param warn Whether to report values that resolve to no country (default
#'   `TRUE`). They join to nothing, so a silent reconciliation failure is the
#'   one thing this verb exists to prevent. Each side is reported separately.
#' @param also_by Key columns to join on besides the country: a character
#'   vector of columns present in both tables, or a named one when the names
#'   differ (`c(year = "yr")` joins `x$year` to `y$yr`). `NULL` (default) joins
#'   on `year` as well whenever both tables have one, and says so;
#'   `character()` joins on the country alone.
#' @param relationship `NULL` (default), or the relationship you expect
#'   between the keys of `x` and `y`, passed on to [dplyr::left_join()]:
#'   `"one-to-one"`, `"one-to-many"`, `"many-to-one"` or `"many-to-many"`.
#'   Given, it replaces the package's own warnings about repeated keys with
#'   dplyr's check, which errors when the join breaks it.
#' @section Panels: one row per country-year:
#' Two country-year panels are joined country-year to country-year: when both
#' tables have a `year` column it becomes part of the key, with a message, so
#' France 2019 meets France 2019 rather than every year of France meeting every
#' other. A panel joined to a cross-section (one side has no `year`) repeats the
#' cross-section's values across the panel's years, and says that too. Pass
#' `also_by` to key on other columns, or `also_by = character()` to join on the
#' country alone.
#'
#' Whatever the keys, a key that appears more than once on *both* sides pairs
#' every copy with every copy. dplyr warns about that many-to-many join only
#' when it is called from the console, never from inside a package, so this
#' verb checks for itself and warns with class `countryatlas_many_to_many`,
#' naming the keys. A key that `x` holds once and `y` repeats returns more
#' rows than `x` has, which warns too (class
#' `countryatlas_row_multiplication`), naming up to five keys. A cross-section
#' meeting a panel's years is the exception, since that is announced already.
#' Say `relationship = "one-to-many"` when one row in and several out is what
#' you mean, and the warning goes; say `"one-to-one"` to have dplyr refuse
#' such a join.
#'
#' @section Joining historical data: the second spine:
#' ISO 3166 was first published in 1974 and never covered colonies, so `iso3c`
#' cannot key anything before about 1970. Correlates of War and Gleditsch-Ward
#' codes can, they run back to the nineteenth century, and
#' [historical_geometry()] is keyed on `gwn`. Setting `key` switches the join
#' onto one of those:
#' ```r
#' country_join(a, b, country, nation, key = "gwn")
#' ```
#' The trade-off is real and worth stating: COW/GW codes cover states ISO never
#' did, but they omit the dependencies and non-sovereign territories ISO does
#' cover, so a modern dataset joined on `gwn` loses Hong Kong, Puerto Rico and
#' the rest -- which the join warns about. Use `iso3c` unless you are working
#' before 1970.
#'
#' @return A tibble joined on a reconciled `iso3c` key.
#' @export
#' @examples
#' a <- data.frame(country = c("Czechia", "South Korea"), gdp = c(1, 2))
#' b <- data.frame(nation = c("Czech Republic", "Korea, Rep."), pop = c(10, 51))
#' country_join(a, b, country, nation)
country_join <- function(x, y, by_x, by_y,
                         origin_x = "country.name",
                         origin_y = "country.name",
                         type = c("left", "inner", "full"),
                         suffix = c(".x", ".y"),
                         key = c("iso3c", "cowc", "cown", "gwn"),
                         warn = TRUE, also_by = NULL, relationship = NULL) {
  type <- rlang::arg_match(type)
  key <- rlang::arg_match(key)
  check_bool(warn, "warn")
  relationship <- check_relationship(relationship)
  bx <- quo_arg_name(rlang::enquo(by_x), "by_x")
  by_ <- quo_arg_name(rlang::enquo(by_y), "by_y")
  if (!bx %in% names(x)) wdj_abort("Column {.val {bx}} not found in {.arg x}.")
  if (!by_ %in% names(y)) wdj_abort("Column {.val {by_}} not found in {.arg y}.")

  x <- tibble::as_tibble(x)
  y <- tibble::as_tibble(y)
  # Replacing an existing key column is usually right -- deriving it is the
  # point of the join -- but doing it in silence is not: eleven other
  # column-adding verbs call warn_overwrite(), and standardize_country() reports
  # exactly this. An `iso3c` the caller had curated by hand was overwritten with
  # whatever the names resolved to, and nothing said so.
  if (warn) {
    # Not when the join column *is* the key column. Joining two tables that are
    # already coded (country_join(a, b, iso3c, iso3c, origin_x = "iso3c",
    # origin_y = "iso3c"), the most natural call there is) warned twice that
    # `iso3c` was "replaced with the code derived from the join column" and
    # advised renaming it "to keep both", when there is only one column and the
    # derivation merely normalises its case and padding.
    for (side in list(list(f = x, nm = "x", by = bx),
                      list(f = y, nm = "y", by = by_))) {
      if (key %in% names(side$f) && !identical(side$by, key)) {
        wdj_warn(c(
          "{.arg {side$nm}} already has {.field {key}}; it is replaced with the
           code derived from the join column.",
          "i" = "Rename it first if you need to keep both."
        ), class = "countryatlas_key_overwritten")
      }
    }
  }
  x[[key]] <- wdj_to_key(x[[bx]], origin = origin_x, key = key, side = "`x`",
                         warn_unresolved = warn, arg = "origin_x")
  y[[key]] <- wdj_to_key(y[[by_]], origin = origin_y, key = key, side = "`y`",
                         warn_unresolved = warn, arg = "origin_y")

  collapsed_y <- character()
  if (warn) {
    warn_key_collapse(x[[bx]], x[[key]], "`x`", bx, key)
    collapsed_y <- warn_key_collapse(y[[by_]], y[[key]], "`y`", by_, key)
  }
  extra <- join_also_by(also_by, x, y, key, c(bx, by_), c("`x`", "`y`"))
  aligned <- align_join_keys(x, y, extra, c("`x`", "`y`"))
  x <- aligned$x
  y <- aligned$y
  if (is.null(relationship)) {
    warn_many_to_many(x, y, c(key, names(extra)), c(key, unname(extra)),
                      "`x`", "`y`")
    warn_row_multiplication(x, y, c(key, names(extra)), c(key, unname(extra)),
                            "`x`", "`y`", y_apart = broadcast_cols(extra, x, y),
                            skip = collapsed_y)
  }
  # many-to-many is declared, not assumed: the two checks above have just said
  # whether keys repeat, which is the warning dplyr withholds from packages.
  run_country_join(type, x, y, by = c(key, extra), suffix = suffix,
                   relationship = relationship)
}

# NULL, or one of dplyr's four relationships, checked here so a typo is
# reported against the verb rather than from inside dplyr.
check_relationship <- function(relationship, call = rlang::caller_env()) {
  if (is.null(relationship)) return(NULL)
  choices <- c("one-to-one", "one-to-many", "many-to-one", "many-to-many")
  if (!is.character(relationship) || length(relationship) != 1L ||
      is.na(relationship) || !relationship %in% choices) {
    wdj_abort(c(
      "{.arg relationship} must be {.code NULL} or one of {.or {.val {choices}}}.",
      "x" = if (is.character(relationship) && length(relationship) == 1L)
        "Got {.val {relationship}}." else
        "Got {.obj_type_friendly {relationship}}."
    ), call = call)
  }
  relationship
}

# The join itself. With no stated relationship the package's own checks have
# run, and dplyr is told not to repeat them; a stated one is dplyr's to
# enforce, and its error is re-headed by the verb. The dplyr verbs are called
# by name so that the error underneath names them, not a local alias.
run_country_join <- function(type, x, y, by, suffix = c(".x", ".y"),
                             relationship = NULL, call = rlang::caller_env()) {
  rel <- relationship %||% "many-to-many"
  join <- function() {
    switch(type,
      left = dplyr::left_join(x, y, by = by, suffix = suffix,
                              na_matches = "never", relationship = rel),
      inner = dplyr::inner_join(x, y, by = by, suffix = suffix,
                                na_matches = "never", relationship = rel),
      full = dplyr::full_join(x, y, by = by, suffix = suffix,
                              na_matches = "never", relationship = rel))
  }
  if (is.null(relationship)) return(join())
  tryCatch(
    join(),
    error = function(e) {
      wdj_abort(c(
        "The tables do not join {.code relationship = \"{relationship}\"}.",
        "i" = "Drop {.arg relationship} to join anyway, with a warning about
               the keys that repeat."
      ), parent = e, call = call, class = "countryatlas_relationship")
    })
}

# The `y` columns that tell apart the rows a cross-section meets on purpose:
# with no `also_by`, a table without `year` joined to one with it repeats each
# of its rows across the years, and join_also_by() has said so.
broadcast_cols <- function(extra, x, y) {
  if (length(extra) || "year" %in% names(x) || !"year" %in% names(y)) {
    return(character())
  }
  "year"
}

# The key columns a country join uses besides the country code itself, as a
# dplyr `by` vector named by the x-side column.
#
# A country join used to key on the country alone, so two country-year panels
# met every year against every year: two countries by two years came back as
# 8 rows, with `year.x` and `year.y`, and no warning -- dplyr shows its
# many-to-many warning only for joins it treats as user-facing, which a join
# inside a package is not. add_indicator() already joined panels on `year`;
# the flagship join now does too, and says so, as dplyr's natural join does.
join_also_by <- function(also_by, x, y, key, by_cols, sides,
                         call = rlang::caller_env()) {
  if (is.null(also_by)) {
    in_x <- "year" %in% names(x)
    in_y <- "year" %in% names(y)
    if (in_x && in_y) {
      wdj_inform(c(
        "Joining on {.field year} as well as {.field {key}}.",
        "i" = "Pass {.code also_by = character()} to join on the country alone."
      ), class = "countryatlas_join_year")
      return(c(year = "year"))
    }
    if (in_x != in_y) {
      panel <- if (in_x) x else y
      yrs <- unique(stats::na.omit(panel$year))
      if (length(yrs) > 1L) {
        flat <- sides[if (in_x) 2L else 1L]
        long <- sides[if (in_x) 1L else 2L]
        wdj_inform(c(
          "{flat} has no {.field year} column, so each of its rows meets all
           {length(yrs)} years of {long}.",
          "i" = "Pass {.arg also_by} to join on another column as well."
        ), class = "countryatlas_join_broadcast")
      }
    }
    return(character())
  }
  if (!is.character(also_by) || anyNA(also_by) || !all(nzchar(also_by))) {
    wdj_abort(c(
      "{.arg also_by} must be a character vector of column names.",
      "x" = if (is.character(also_by)) "It contains a missing or empty name."
            else "Got {.obj_type_friendly {also_by}}.",
      "i" = 'Write {.code also_by = "year"}, or {.code also_by = c(year = "yr")}
             when the two tables name it differently.'
    ), call = call)
  }
  x_cols <- names(also_by) %||% also_by
  x_cols[!nzchar(x_cols)] <- also_by[!nzchar(x_cols)]
  y_cols <- unname(also_by)
  bad <- intersect(c(x_cols, y_cols), c(key, by_cols))
  if (length(bad)) {
    wdj_abort(c(
      "{.arg also_by} cannot include the country column or the derived key.",
      "x" = "Got {.field {bad}}.",
      "i" = "The country is always part of the key; {.arg also_by} adds to it."
    ), call = call)
  }
  for (i in 1:2) {
    have <- names(if (i == 1L) x else y)
    want <- if (i == 1L) x_cols else y_cols
    miss <- setdiff(want, have)
    if (length(miss)) {
      wdj_abort(c(
        "{.arg also_by} names {cli::qty(length(miss))}{?a column/columns}
         {sides[i]} does not have: {.field {miss}}.",
        "i" = "Name the {.code x} column and the {.code y} column, as in
               {.code also_by = c(year = \"yr\")}, when they differ."
      ), call = call)
    }
  }
  stats::setNames(y_cols, x_cols)
}

# The extra key columns of a country join, made joinable. The automatic year
# key that 4.0.0 added met year columns of different types with dplyr's raw
# "Can't join `x$year` with `y$year` due to incompatible types", headed by an
# internal call: an integer year against a character one, as a CSV read
# without column types gives, or against a factor. Whole numbers written as
# text, or held in a factor, are converted to numbers, with a message; any
# other pair of types that cannot meet is refused with both types named.
align_join_keys <- function(x, y, extra, sides, call = rlang::caller_env()) {
  kind <- function(v) {
    if (is.factor(v) || is.character(v)) "text" else
      if (is.numeric(v)) "number" else class(v)[1L]
  }
  as_whole <- function(v) {
    s <- trimws(as.character(v))
    n <- suppressWarnings(as.numeric(s))
    ok <- is.na(s) | (!is.na(n) & grepl("^-?[0-9]+$", s))
    if (all(ok)) n else NULL
  }
  for (i in seq_along(extra)) {
    xc <- names(extra)[i]
    yc <- unname(extra)[i]
    kx <- kind(x[[xc]])
    ky <- kind(y[[yc]])
    if (identical(kx, ky)) next
    if (setequal(c(kx, ky), c("number", "text"))) {
      txt <- if (kx == "text") 1L else 2L
      col <- c(xc, yc)[txt]
      conv <- as_whole(if (txt == 1L) x[[xc]] else y[[yc]])
      if (!is.null(conv)) {
        if (txt == 1L) x[[xc]] <- conv else y[[yc]] <- conv
        wdj_inform(c(
          "{.field {col}} in {sides[txt]} holds whole numbers as text; it is
           converted to numbers so it can join {sides[3L - txt]}."
        ), class = "countryatlas_key_coerced")
        next
      }
    }
    wdj_abort(c(
      "Can't join {.field {xc}} of {sides[1L]} with {.field {yc}} of
       {sides[2L]}: one is {.cls {class(x[[xc]])[1L]}}, the other
       {.cls {class(y[[yc]])[1L]}}.",
      "i" = "Convert one to the other's type first, or pass
             {.code also_by = character()} to join on the country alone."
    ), class = "countryatlas_key_type", call = call)
  }
  list(x = x, y = y)
}

# Warn when a join key appears more than once on both sides, which pairs every
# copy with every copy. dplyr has this warning but suppresses it for joins made
# from package code, so the verbs that join for the caller have to say it
# themselves. Keys with a missing part never match (na_matches = "never"), so
# they are not counted.
warn_many_to_many <- function(x, y, x_cols, y_cols, x_side, y_side,
                              call = rlang::caller_env()) {
  keys_of <- function(d, cols) {
    k <- d[, cols, drop = FALSE]
    ok <- stats::complete.cases(k)
    out <- do.call(paste, c(unname(lapply(k, as.character)), sep = " "))
    out[ok]
  }
  kx <- keys_of(x, x_cols)
  ky <- keys_of(y, y_cols)
  both <- intersect(unique(kx[duplicated(kx)]), unique(ky[duplicated(ky)]))
  if (!length(both)) return(invisible(character(0)))
  wdj_warn(c(
    "{length(both)} key{?s} appear{?s/} more than once in both {x_side} and
     {y_side}, so the join pairs every copy with every copy.",
    "*" = "{.val {utils::head(both, 5)}}",
    "i" = "Add the column that tells the rows apart with {.arg also_by}, or
           de-duplicate one side first."
  ), class = "countryatlas_many_to_many", call = call)
  invisible(both)
}

# Warn when a key that `x` holds once matches several rows of `y`, so the join
# returns more rows than `x` has: two countries in, France twice in `y`, and
# three rows came back with no condition. dplyr's own check is off (the join
# is declared many-to-many so that dplyr does not warn from inside a package),
# and warn_many_to_many() looks only at keys repeated on both sides. Keys
# repeated in `x` too were reported there. `y_apart` names `y` columns whose
# rows are meant to repeat a key (a panel's years met by a cross-section), and
# `skip` the codes warn_key_collapse() has already reported.
warn_row_multiplication <- function(x, y, x_cols, y_cols, x_side, y_side,
                                    y_apart = character(), skip = character(),
                                    hint = "Pass {.code relationship =
                                            \"one-to-many\"} if that is what
                                            you mean, or de-duplicate {y_side}
                                            first.",
                                    call = rlang::caller_env()) {
  keys_of <- function(d, cols) {
    k <- d[, cols, drop = FALSE]
    out <- do.call(paste, c(unname(lapply(k, as.character)), sep = " "))
    out[!stats::complete.cases(k)] <- NA_character_
    out
  }
  kx <- keys_of(x, x_cols)
  ky <- keys_of(y, y_cols)
  ky_apart <- if (length(y_apart)) keys_of(y, c(y_cols, y_apart)) else ky
  rep_x <- unique(kx[!is.na(kx) & duplicated(kx)])
  dup_y <- !is.na(ky) & !is.na(ky_apart) &
    (duplicated(ky_apart) | duplicated(ky_apart, fromLast = TRUE))
  if (length(skip)) dup_y <- dup_y & !as.character(y[[y_cols[1L]]]) %in% skip
  hit <- setdiff(intersect(unique(ky[dup_y]), kx[!is.na(kx)]), rep_x)
  if (!length(hit)) return(invisible(character(0)))
  sel <- dup_y & ky %in% hit
  n_extra <- sum(sel) - length(unique(ky_apart[sel]))
  shown <- unique(ky_apart[sel])
  wdj_warn(c(
    "{length(hit)} key{?s} held once by {x_side}
     {cli::qty(length(hit))}{?appears/appear} more than once in {y_side}, so
     the join returns {n_extra} more row{?s} than {x_side} has.",
    "*" = "{.val {utils::head(shown, 5)}}",
    "i" = hint
  ), class = "countryatlas_row_multiplication", call = call)
  invisible(hit)
}

# Standardisation can map two distinct inputs onto one code -- "France" and
# "FRANCE ", or "Congo" and "Congo-Kinshasa" -- and the join then silently
# multiplies the other side's rows. dplyr does not warn: with unique keys on one
# side that is an ordinary one-to-many, not the many-to-many it flags. So the
# user sees a frame that looks fine, in which one country is counted twice.
# Only the *collapse* is worth reporting: duplicates already present in the
# input are the caller's own, and a country-by-year panel is a legitimate
# one-to-many.
warn_key_collapse <- function(orig, key, side, by_name, key_name,
                              hint = "Aggregate or de-duplicate {side} first if
                                      one row per country was intended; pass
                                      {.code warn = FALSE} to silence this.") {
  # Returns the codes it reported, so a caller running a second, broader
  # duplicate check does not say the same thing twice: a collapsed key is by
  # definition also a repeated one.
  ok <- !is.na(key)
  if (!any(ok)) return(invisible(character(0)))
  orig <- as.character(orig)[ok]
  key <- key[ok]
  dup_keys <- unique(key[duplicated(key)])
  # Keep only the codes reached from more than one distinct input value.
  collapsed <- dup_keys[vapply(dup_keys, function(k)
    length(unique(orig[key == k])) > 1L, NA)]
  if (!length(collapsed)) return(invisible(character(0)))
  shown <- utils::head(collapsed, 5)
  detail <- vapply(shown, function(k) {
    paste0(k, " <- ", paste(unique(orig[key == k]), collapse = ", "))
  }, character(1))
  # Both agreements sit directly after the count with nothing interpolated
  # between: cli keys {?s} to the most recent numeric interpolation, and naming
  # the column first gave "2 iso3c value in `y` is reached".
  wdj_warn(c(
    "{.field {key_name}} in {side}: {length(collapsed)} value{?s} {?is/are}
     reached from more than one {.field {by_name}}, so the join repeats rows.",
    "*" = "{.val {detail}}",
    "i" = hint
  ), class = "countryatlas_key_collapse")
  invisible(collapsed)
}

#' Join many messy country tables on the ISO spine
#'
#' `r lifecycle::badge("stable")`
#' The many-table generalisation of [country_join()]: reduce-join a list of data
#' frames that each key on country names or codes, reconciling every one to
#' `iso3c` first.
#'
#' @param tables A list of data frames.
#' @param by A single country-column name present in every table, or a character
#'   vector giving the column for each table.
#' @param origin countrycode origin scheme(s) for the key column(s) (default
#'   `"country.name"`; length 1 or one per table).
#' @param type Join type: `"full"` (default), `"left"` or `"inner"`.
#' @param key Which code system to join on, as in [country_join()]: `"iso3c"`
#'   (default), or `"cowc"`/`"cown"`/`"gwn"` for historical work that predates
#'   ISO 3166. Each table reports separately on the countries the alternate key
#'   cannot carry.
#' @param warn Whether to report values that resolve to no country (default
#'   `TRUE`), per table, as [country_join()] does per side.
#' @param also_by Key columns to join on besides the country, present in every
#'   table. `NULL` (default) joins on `year` as well wherever both sides of a
#'   step have one, as [country_join()] does; `character()` joins on the
#'   country alone. See *Panels* in [country_join()].
#' @param relationship `NULL` (default), or the relationship expected between
#'   the tables joined so far and the next one, passed on to dplyr as in
#'   [country_join()]: one value for every step, or one per step (one fewer
#'   than there are tables), since a step that repeats rows changes what the
#'   next one meets. `NULL` warns when a step repeats rows.
#'
#' @return A single tibble joined on `key` (clashing non-key columns get
#'   dplyr's default `.x`/`.y` suffixes).
#' @export
#' @examples
#' a <- data.frame(country = c("Czechia", "South Korea"), gdp = c(1, 2))
#' b <- data.frame(country = c("Czech Republic", "Korea, Rep."), pop = c(10, 51))
#' d <- data.frame(country = c("Czechia", "Korea"), area = c(79, 100))
#' country_join_all(list(a, b, d), by = "country")
country_join_all <- function(tables, by, origin = "country.name",
                             type = c("full", "left", "inner"),
                             key = c("iso3c", "cowc", "cown", "gwn"),
                             warn = TRUE, also_by = NULL, relationship = NULL) {
  type <- rlang::arg_match(type)
  key <- rlang::arg_match(key)
  check_bool(warn, "warn")
  if (!is.list(tables) || !length(tables)) {
    wdj_abort("{.arg tables} must be a non-empty list of data frames.")
  }
  # See abort_bare_column(): `by` takes column names as strings, and
  # `by = country` otherwise died on base R's "object 'country' not found" at
  # the first use below: the same slip country_join() next door, which takes
  # its keys unquoted, invites.
  by_expr <- substitute(by)
  by <- tryCatch(force(by), error = function(e) {
    abort_bare_column(by_expr, "by", e)
  })
  if (!is.character(by) || !length(by) || anyNA(by)) {
    wdj_abort(c(
      "{.arg by} must name the country column: one string, or one per table.",
      # See check_string(): a function or environment cannot be formatted.
      "x" = if (is.function(by) || is.environment(by)) "Got {.cls {class(by)[1]}}."
            else if (!length(by)) "Got 0 values." else "Got {.val {by}}."
    ))
  }
  n <- length(tables)
  by <- if (length(by) == 1L) rep(by, n) else by
  origin <- if (length(origin) == 1L) rep(origin, n) else origin
  if (length(origin) != n) {
    wdj_abort("{.arg origin} must be length 1 or length {n} (one scheme per table).")
  }
  if (length(by) != n) {
    wdj_abort("{.arg by} must be length 1 or length {n} (one column per table).")
  }
  steps <- max(n - 1L, 1L)
  if (!is.null(relationship)) {
    if (!is.character(relationship) ||
        !length(relationship) %in% unique(c(1L, steps))) {
      wdj_abort(c(
        "{.arg relationship} must be {.code NULL}, one value, or one value per
         join step ({steps}).",
        "x" = if (is.character(relationship))
          "Got {length(relationship)} value{?s}." else
          "Got {.obj_type_friendly {relationship}}."
      ))
    }
    relationship <- rep_len(vapply(relationship, check_relationship, "",
                                   call = environment(), USE.NAMES = FALSE),
                            steps)
  }

  prepped <- lapply(seq_len(n), function(i) {
    tb <- tibble::as_tibble(tables[[i]])
    if (!by[i] %in% names(tb)) {
      wdj_abort("Column {.val {by[i]}} not found in table {i}.",
                call = verb_env())
    }
    # Same silence as country_join(), once per table, and the same exception
    # when the country column is the key column itself.
    if (warn && key %in% names(tb) && !identical(by[i], key)) {
      wdj_warn(c(
        "Table {i} already has {.field {key}}; it is replaced with the code
         derived from {.val {by[i]}}.",
        "i" = "Rename it first if you need to keep both."
      ), class = "countryatlas_key_overwritten")
    }
    tb[[key]] <- wdj_to_key(tb[[by[i]]], origin = origin[i], key = key,
                            side = sprintf("table %d", i),
                            warn_unresolved = warn, call = verb_env())
    # Same collapse hazard as country_join(), once per table.
    collapsed <- if (warn) {
      warn_key_collapse(tb[[by[i]]], tb[[key]], sprintf("table %d", i),
                        by[i], key)
    } else character()
    attr(tb, "wdj_collapsed") <- collapsed
    tb
  })
  if (!is.null(also_by)) {
    if (!is.null(names(also_by))) {
      wdj_abort(c(
        "{.arg also_by} must name columns present in every table, unnamed.",
        "i" = "A named {.arg also_by} pairs two tables' column names, which
               only {.fn country_join} has; rename the columns to match first."
      ))
    }
    # Validated against every table up front, so a column missing from the
    # fourth table is reported before three joins have run.
    for (i in seq_len(n)) {
      join_also_by(also_by, prepped[[i]], prepped[[i]], key, by[i],
                   rep(sprintf("table %d", i), 2L))
    }
  }
  out <- prepped[[1L]]
  said_year <- FALSE
  for (i in seq_len(n)[-1L]) {
    nxt <- prepped[[i]]
    extra <- if (is.null(also_by)) {
      # The same rule as country_join(), applied at each step, but said once
      # per call rather than once per table.
      yr <- intersect("year", intersect(names(out), names(nxt)))
      if (length(yr) && !said_year) {
        wdj_inform(c(
          "Joining on {.field year} as well as {.field {key}}.",
          "i" = "Pass {.code also_by = character()} to join on the country
                 alone."
        ), class = "countryatlas_join_year")
        said_year <- TRUE
      }
      stats::setNames(yr, yr)
    } else stats::setNames(also_by, also_by)
    so_far <- if (i == 2L) "table 1" else sprintf("tables 1-%d", i - 1L)
    aligned <- align_join_keys(out, nxt, extra,
                               c(so_far, sprintf("table %d", i)))
    collapsed <- attr(nxt, "wdj_collapsed")
    out <- aligned$x
    nxt <- aligned$y
    rel <- relationship[i - 1L]
    if (is.null(relationship)) {
      warn_many_to_many(out, nxt, c(key, names(extra)), c(key, unname(extra)),
                        so_far, sprintf("table %d", i))
      warn_row_multiplication(out, nxt, c(key, names(extra)),
                              c(key, unname(extra)), so_far,
                              sprintf("table %d", i),
                              y_apart = broadcast_cols(extra, out, nxt),
                              skip = collapsed,
                              hint = "Pass {.arg relationship}, one value per
                                      step, if that is what you mean, or
                                      de-duplicate {y_side} first.")
    }
    attr(out, "wdj_collapsed") <- NULL
    out <- run_country_join(type, out, nxt, by = c(key, extra),
                            relationship = rel)
  }
  attr(out, "wdj_collapsed") <- NULL
  out
}
