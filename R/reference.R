# Reference data & code translation ---------------------------------------------

# Friendly shortcut -> countrycode destination scheme.
convert_dest_map <- function() {
  c(
    iso3c        = "iso3c",
    iso2c        = "iso2c",
    iso3n        = "iso3n",
    country      = "country.name.en",
    country.name = "country.name.en",
    name         = "country.name.en",
    continent    = "continent",
    region       = "region",
    region23     = "region23",
    un_region    = "un.region.name",
    flag         = "unicode.symbol",
    currency     = "iso4217c",
    tld          = "cctld",
    calling_code = "telephone",
    cown         = "cown",
    cowc         = "cowc",
    p4n          = "p4n",
    p5n          = "p5n",
    gwn          = "gwn",
    vdem         = "vdem",
    imf          = "imf",
    fao          = "fao",
    fips         = "fips",
    gaul         = "gaul",
    wb           = "wb",
    un           = "un"
  )
}

#' Friendly country-code conversion
#'
#' `r lifecycle::badge("stable")`
#' A discoverable wrapper around [countrycode::countrycode()] exposing the full
#' set of schemes with first-class shortcuts for the high-value ones: flag
#' emoji, currency, top-level domain, continent/region and research codes
#' (Correlates of War, Polity, Gleditsch-Ward, V-Dem, IMF, FAO, FIPS, GAUL).
#'
#' @param x A vector of country names or codes.
#' @param to Destination scheme. A shortcut (`"iso3c"`, `"flag"`, `"currency"`,
#'   `"tld"`, `"continent"`, `"region"`, `"calling_code"`, `"cown"`, ...), a
#'   localized name
#'   `"name_<lang>"` (`"name_fr"`, `"name_es"`, `"name_zh"`, ... -- any
#'   language in countrycode's CLDR tables), or any raw countrycode
#'   destination.
#' @param origin Origin scheme (default `"country.name"`), as every other
#'   function that reads country identifiers calls it.
#' @param custom_match Optional overrides (default [country_overrides()]).
#' @param warn Whether to warn about inputs that match no country (default
#'   `TRUE`). A recognised country whose destination value is genuinely
#'   missing -- countrycode has no currency for Kosovo -- returns `NA`
#'   without warning.
#' @param from `r lifecycle::badge("defunct")` Use `origin`.
#'
#' @return A vector of converted codes.
#' @export
#' @examples
#' convert_country(c("Japan", "Brazil"), to = "flag")
#' convert_country("Germany", to = "currency")
#' convert_country(c("USA", "France"), to = "continent")
#' convert_country(c("Germany", "United States"), to = "name_fr")
convert_country <- function(x, to = "iso3c", origin = "country.name",
                            custom_match = country_overrides(), warn = TRUE,
                            from = deprecated()) {
  if (lifecycle::is_present(from)) {
    lifecycle::deprecate_stop("4.0.0", "convert_country(from)",
                              "convert_country(origin)")
  }
  from <- origin
  origin_arg <- "origin"
  check_bool(warn, "warn")
  check_string(to, "to")
  check_string(from, origin_arg)
  m <- convert_dest_map()
  dest <- if (to %in% names(m)) {
    m[[to]]
  } else if (grepl("^name_[a-z]{2,3}(_[a-z]+)?$", to)) {
    # Localized names: name_fr -> cldr.name.fr (countrycode's CLDR tables).
    sub("^name_", "cldr.name.", to)
  } else {
    to
  }
  # `to` reached countrycode as `destination` with only check_string() behind
  # it, so a typo produced "The `destination` argument must be a string ... one
  # of the column names in the conversion directory (by default: `codelist`)"
  # -- an argument and a directory the caller never mentioned. Check it here,
  # against the mapped value, so shortcuts and name_xx still pass.
  dest_ok <- tryCatch(names(countrycode::codelist), error = function(e) NULL)
  if (length(dest_ok) && !dest %in% dest_ok) abort_bad_destination(to, "to")
  # When reading names, iso3c or iso2c, resolve to the override-corrected
  # iso3c first and then convert iso3c -> destination, so curated entities
  # (Kosovo, Canary Islands, ...) resolve for EVERY destination, not just
  # iso3c, and the iso2c the package writes for them reads back.
  if (from %in% c("country.name", "iso3c", "iso2c")) {
    iso <- wdj_to_iso3c(x, origin = from, custom_match = custom_match,
                        arg = origin_arg)
    # Report inputs that resolve to no country at all. A recognised country
    # whose *destination* value is genuinely missing (countrycode has no
    # currency for Kosovo) is a data gap, not a matching failure, so it does
    # not warn -- otherwise sparse destinations like `cown` would cry wolf.
    warn_unmatched_input(x, iso, warn)
    if (identical(dest, "iso3c")) return(iso)
    out <- suppressWarnings(
      countrycode::countrycode(iso, origin = "iso3c", destination = dest, warn = FALSE)
    )
    # A handful of user-assigned codes (Kosovo's XKX) have NO row at all in
    # countrycode::codelist, so the iso3c round-trip above is NA for every
    # destination -- even ones (flag, name, region) that countrycode's own
    # country.name matching resolves directly. Recover those from the
    # original name rather than lose information the iso3c hop doesn't have.
    if (identical(from, "country.name")) {
      miss <- is.na(out)
      if (any(miss)) {
        out[miss] <- suppressWarnings(
          countrycode::countrycode(x[miss], origin = "country.name",
                                   destination = dest, warn = FALSE)
        )
      }
    }
    # Codes with no codelist row at all (XKX) are still NA here -- and from
    # a code there is no name to recover from. Apply the same curated
    # fallback standardize_country() uses, so convert_country(),
    # locate_country() and country_borders() all agree with it.
    out <- apply_fallback_dest(iso, out, dest)
    return(out)
  }
  # Any scheme other than country.name/iso3c skips the iso3c hop above, so
  # this is the one countrycode call `from` reaches directly -- and it was the
  # one place the guard in wdj_to_iso3c() could not cover. A bad `from` blamed
  # `origin`, which is not an argument of this function.
  out <- tryCatch(
    suppressWarnings(
      countrycode::countrycode(x, origin = from, destination = dest,
                               warn = FALSE)
    ),
    error = function(e) {
      if (grepl("`origin`", conditionMessage(e), fixed = TRUE)) {
        abort_bad_origin(from, e, rlang::caller_env(), origin_arg)
      }
      stop(e)
    }
  )
  # No intermediate iso3c here, so the single hop is the match.
  warn_unmatched_input(x, out, warn)
  out
}

# countrycode destination -> the column of wdj_code_fallback() that fills it.
fallback_dest_col <- function(dest) {
  switch(dest,
         iso2c = "iso2c", continent = "continent", region = "region",
         country.name.en = "country", unicode.symbol = "flag",
         NULL)
}

# Fill a converted vector from the curated fallback table where the iso3c
# round-trip left it NA.
apply_fallback_dest <- function(iso, out, dest) {
  col <- fallback_dest_col(dest)
  if (is.null(col)) return(out)
  apply_code_fallback(tibble::tibble(iso3c = iso, "{col}" := out))[[col]]
}

# `warn = TRUE` has to warn from here: countrycode's own warning is suppressed
# throughout, because it also fires on intermediate hops that
# convert_country() goes on to recover.
warn_unmatched_input <- function(x, matched, warn) {
  if (!isTRUE(warn)) return(invisible(NULL))
  x <- as.character(x)
  miss <- unique(x[!is.na(x) & nzchar(x) & is.na(matched)])
  if (!length(miss)) return(invisible(NULL))
  wdj_warn(c(
    "{length(miss)} value{?s} could not be matched to a country:",
    "*" = "{.val {miss}}",
    "i" = "Use {.fn check_country_match} to inspect, or pass {.arg custom_match}."
  ))
  invisible(NULL)
}

#' The countrycode codelist as a tidy tibble
#'
#' `r lifecycle::badge("stable")`
#' The whole [countrycode::codelist] reshaped into a tidy, pipeable lookup you
#' can `filter()` / `join()` directly -- one row per country.
#'
#' @param codes Optional character vector of column names to keep (in addition
#'   to `iso3c`). If `NULL`, a useful default subset is returned.
#'
#' @return A tibble, one row per country.
#' @export
#' @examples
#' country_codes()
#' country_codes(c("iso2c", "continent", "currency"))
country_codes <- function(codes = NULL) {
  # `codes` names columns as strings; a bare `codes = iso3c` died on base R's
  # "object 'iso3c' not found".
  codes_expr <- substitute(codes)
  codes <- tryCatch(force(codes), error = function(e) {
    abort_bare_column(codes_expr, "codes", e)
  })
  cl <- tibble::as_tibble(countrycode::codelist)
  # Friendly name -> raw codelist column, with the inverse for renaming output.
  raw_of <- c(country = "country.name.en", iso3c = "iso3c", iso2c = "iso2c",
              iso3n = "iso3n", continent = "continent", region = "region",
              region23 = "region23", un_region = "un.region.name",
              currency = "iso4217c", tld = "cctld", flag = "unicode.symbol")
  default <- c("country", "iso3c", "iso2c", "iso3n", "continent", "region",
               "region23", "currency", "tld", "flag")
  friendly <- if (is.null(codes)) default else unique(c("country", "iso3c", codes))
  # Allow either friendly names or raw codelist column names.
  raw <- vapply(friendly, function(f) {
    if (f %in% names(raw_of)) raw_of[[f]] else f
  }, character(1))
  inv <- stats::setNames(names(raw_of), raw_of)
  # A name that is neither a friendly shortcut nor a real codelist column used
  # to be dropped in silence, so a typo ("curency") returned a table quietly
  # missing that column.
  unknown <- names(raw)[!raw %in% names(cl)]
  if (length(unknown)) {
    wdj_abort(c(
      "Unknown column{cli::qty(length(unknown))}{?s}: {.val {unknown}}.",
      "i" = "Use a shortcut ({.val {names(raw_of)}}) or a {.code countrycode::codelist} column name."
    ))
  }
  # De-duplicated: `codes` may name a raw codelist column that a friendly
  # shortcut already maps to -- country_codes("country.name.en") resolved
  # "country" and "country.name.en" to the same column, so the subset carried
  # it twice, both renamed to "country", and dplyr::filter() below died on
  # "Can't transform a data frame with duplicate names". The documented
  # contract is that either spelling is accepted, so accept both and keep one.
  keep <- raw[!duplicated(unname(raw))]
  out <- cl[, unname(keep), drop = FALSE]
  # Rename raw columns back to friendly names where we know them.
  names(out) <- vapply(names(out), function(nm) {
    if (nm %in% names(inv)) inv[[nm]] else nm
  }, character(1))
  dplyr::filter(out, !is.na(.data$iso3c))
}

#' Country-group membership
#'
#' `r lifecycle::badge("stable")`
#' Answers the constant question "is this country in the EU / OECD / G7 / G20 /
#' BRICS / ...?" from a curated membership table. By default that is the current
#' snapshot ([country_groups_tbl]); pass `as_of` to ask the question of a
#' particular date, which is what a panel needs.
#'
#' @param group One or more group names: any of `"EU"`, `"OECD"`, `"G7"`,
#'   `"G20"`, `"BRICS"`, `"ASEAN"`, `"EFTA"`, `"Commonwealth"`, `"OPEC"`,
#'   `"EuroZone"`, `"NATO"`, `"Mercosur"`, `"GCC"`, `"Nordic"`, `"Visegrad"`,
#'   `"SCO"`, `"CPTPP"`, `"RCEP"`, `"EAC"`, `"SADC"`, `"APEC"`,
#'   `"ArabLeague"`, `"AU"` (the African Union), `"ECOWAS"`, `"CARICOM"` and
#'   `"PIF"` (the Pacific Islands Forum). If `NULL`, the whole table is
#'   returned.
#' @param as_of A date (or a year) at which to evaluate membership. `NULL`
#'   (default) uses the current snapshot. **A bare year means 1 January of that
#'   year**, not "at some point during it": `as_of = 2013` is 2013-01-01, so
#'   Croatia -- which joined the EU on 2013-07-01 -- is not yet a member. Pass a
#'   `"YYYY-MM-DD"` string or a `Date` when the month matters. See the section
#'   below.
#'
#' @return A tibble of `group`, `iso3c`, `country`; with `as_of`, also `from`
#'   and `to`.
#'
#' @section Membership changes, and which groups are dated:
#' A snapshot silently misstates any panel that spans an accession. An EU panel
#' over 2015-2020 either includes the United Kingdom throughout or excludes it
#' throughout, and both are wrong:
#' ```r
#' "GBR" %in% country_groups("EU", as_of = 2016)$iso3c   # TRUE
#' "GBR" %in% country_groups("EU", as_of = 2021)$iso3c   # FALSE
#' ```
#' [country_groups_history] carries dated membership for twenty groups: EU,
#' EuroZone, NATO, OECD, ASEAN, EFTA, GCC, Mercosur, Nordic, Visegrad, BRICS,
#' G7, G20, SCO, CPTPP, RCEP, EAC, SADC, APEC and the Arab League, with
#' suspensions as spells of their own: Syria is not counted in the Arab League
#' from 2011 to 2023. The Commonwealth, OPEC, the African Union, ECOWAS,
#' CARICOM and the Pacific Islands Forum are **not** dated: their histories
#' involve suspensions, readmissions and dates the sources give unevenly, and
#' a fabricated date is worse than an absent one ([country_groups_history]
#' gives the reason for each). Asking for `as_of` on those warns and falls
#' back to the snapshot.
#'
#' @seealso [in_group()], [country_groups_history], [country_timeline()]
#' @export
#' @examples
#' country_groups("EU")
#' country_groups(c("G7", "BRICS"))
#' # the UK was a member in 2016 and not in 2021
#' nrow(country_groups("EU", as_of = 2016))
#' nrow(country_groups("EU", as_of = 2021))
country_groups <- function(group = NULL, as_of = NULL) {
  tbl <- countryatlas::country_groups_tbl
  valid <- unique(tbl$group)
  if (!is.null(group)) {
    # setdiff() below coerces, which dies on a function, an environment or a
    # formula ("cannot coerce type 'closure' to vector of type 'any'",
    # "duplicated() applies only to vectors") before any check runs -- so the
    # caller saw a base R message naming neither `group` nor this function.
    if (!is.atomic(group)) {
      wdj_abort(c(
        "{.arg group} must be a group name, or a vector of them.",
        "x" = "Got {.cls {class(group)[1]}}.",
        "i" = "Available groups: {.val {valid}}."
      ))
    }
    bad <- setdiff(group, valid)
    if (length(bad)) {
      wdj_abort(c(
        # cli::qty(): with {?s} ahead of the value, cli reaches for the most
        # recent interpolation to get a quantity, and a *numeric* vector there
        # is read as the quantity itself, which must be length 1, so a
        # length-2 numeric died on cli's own "length(object) == 1 is not TRUE"
        # instead of reporting the bad input. A character vector works, which
        # is why this only showed up for numeric arguments. qty(length(x))
        # states the count outright; qty(x) on a numeric hits the same trap,
        # since cli reads a numeric as the count itself.
        "Unknown group{cli::qty(length(bad))}{?s}: {.val {bad}}.",
        "i" = "Available groups: {.val {valid}}."
      ))
    }
  }
  if (is.null(as_of)) {
    if (is.null(group)) return(tbl)
    grp <- group
    return(dplyr::filter(tbl, .data$group %in% grp))
  }

  when <- as_of_date(as_of)
  hist <- countryatlas::country_groups_history
  want <- group %||% valid
  dated <- intersect(want, unique(hist$group))
  undated <- setdiff(want, dated)
  if (length(undated)) {
    wdj_warn(c(
      "No dated membership for {.val {undated}}; using the current snapshot.",
      "i" = "See {.help countryatlas::country_groups_history} for which groups
             are dated and why the others are not."
    ))
  }
  out <- dplyr::filter(
    hist, .data$group %in% dated, .data$from <= when,
    is.na(.data$to) | .data$to > when
  )
  # A suspended country is not counted as a member while suspended.
  if ("status" %in% names(out)) {
    out <- out[out$status == "member", , drop = FALSE]
    out$status <- NULL
  }
  if (length(undated)) {
    snap <- dplyr::filter(tbl, .data$group %in% undated)
    snap$from <- as.Date(NA); snap$to <- as.Date(NA)
    out <- dplyr::bind_rows(out, snap)
  }
  dplyr::arrange(out, .data$group, .data$iso3c)
}

# Accept a Date, a year number, or a parseable date string. A bare year means
# "as at 1 January", which is the convention every annual panel already uses.
# Scalar: country_groups() returns one table, for one date.
as_of_date <- function(as_of, call = rlang::caller_env()) {
  if (length(as_of) != 1L) {
    wdj_abort(c(
      "{.arg as_of} must be a single date here.",
      "x" = "Got {length(as_of)} values.",
      "i" = "{.fn country_groups} returns one table for one date;
             {.fn in_group} takes one date per country."
    ), call = call)
  }
  d <- as_of_dates(as_of, 1L, call = call)
  if (is.na(d)) {
    wdj_abort("{.arg as_of} must be a single non-missing date.", call = call)
  }
  d
}

# The vectorised reading behind in_group(): one date per element, `NA` where
# the input is missing. A Date passes through; a whole number between 1000 and
# 3000 (or a string of one) is 1 January of that year; any other string must
# parse as a date. Length 1 is recycled to `n`.
as_of_dates <- function(as_of, n, call = rlang::caller_env(), arg = "as_of",
                        column = FALSE) {
  # `column`: the dates are a frame's `year` column rather than an argument,
  # so the message names the column. classify_countries() on a year of 2026.5
  # blamed `as_of`, an argument the caller had not passed.
  if (!(length(as_of) %in% c(1L, n))) {
    wdj_abort(c(
      "{.arg {arg}} must have length 1 or the length of {.arg x} ({n}).",
      "x" = "Got {length(as_of)}."
    ), call = call)
  }
  # `got` is the offending values, or NULL to name the type; interpolated by
  # cli itself, so a value holding braces is shown rather than evaluated.
  refuse <- function(got = NULL) {
    head_msg <- if (column) {
      "The {.field {arg}} column must hold {.cls Date}s, four-digit years, or
       {.val YYYY-MM-DD} strings."
    } else {
      "{.arg {arg}} must be a {.cls Date}, a four-digit year, or a
       {.val YYYY-MM-DD} string."
    }
    wdj_abort(c(head_msg, "x" = if (is.null(got)) {
      "Got {.obj_type_friendly {as_of}}."
    } else "Got {.val {got}}."), call = call)
  }
  bad_type <- function() refuse()
  if (is.factor(as_of)) as_of <- as.character(as_of)
  out <- if (inherits(as_of, "Date")) {
    as_of
  } else if (is.numeric(as_of)) {
    ok <- is.na(as_of) | (is.finite(as_of) & as_of == round(as_of) &
                            as_of > 1000 & as_of < 3000)
    if (!all(ok)) {
      refuse(utils::head(unique(as_of[!ok]), 5))
    }
    d <- rep(as.Date(NA), length(as_of))
    d[!is.na(as_of)] <- as.Date(sprintf("%d-01-01", as.integer(as_of[!is.na(as_of)])))
    d
  } else if (is.character(as_of)) {
    v <- trimws(as_of)
    d <- rep(as.Date(NA), length(v))
    yr <- !is.na(v) & grepl("^[0-9]{4}$", v)
    d[yr] <- as.Date(sprintf("%s-01-01", v[yr]))
    rest <- !is.na(v) & !yr
    # as.Date() *errors* on an unparseable string rather than returning NA, and
    # it reads the format from the first element alone, so each is parsed on
    # its own: one bad value is named, not blamed on the whole vector.
    d[rest] <- as.Date(vapply(v[rest], function(z) {
      as.numeric(tryCatch(as.Date(z, optional = TRUE), error = function(e) NA))
    }, numeric(1)))
    bad <- rest & is.na(d)
    if (any(bad)) {
      refuse(utils::head(unique(as_of[bad]), 5))
    }
    d
  } else if (all(is.na(as_of)) && is.logical(as_of)) {
    rep(as.Date(NA), length(as_of))
  } else bad_type()
  if (length(out) == 1L) out <- rep(out, n)
  out
}

#' Is a country in a group?
#'
#' `r lifecycle::badge("stable")`
#' A vectorised membership predicate built on [country_groups()].
#'
#' @param x A vector of country names or codes.
#' @param group A single group name (see [country_groups()]).
#' @param origin How to read `x` (default `"country.name"`).
#' @param as_of A date or year at which to evaluate membership: one value for
#'   every element of `x`, or one per element, so a panel can ask about each
#'   row's own year (`mutate(eu = in_group(iso3c, "EU", "iso3c", as_of =
#'   year))`). `NULL` (default) uses the current snapshot. A bare year means 1
#'   January of that year, so use a `"YYYY-MM-DD"` string when an accession or
#'   exit falls mid-year. See [country_groups()].
#'
#' @return A logical vector the same length as `x`. A value `origin` cannot
#'   resolve to an ISO code answers `FALSE` -- the same as a country that is
#'   genuinely outside the group -- so run [check_country_match()] first if you
#'   need to tell "not a member" from "not recognised". A missing `as_of`
#'   answers `NA`: membership at an unknown date is unknown.
#' @seealso [country_groups()], [country_groups_history]
#' @export
#' @examples
#' in_group(c("France", "United States", "Japan"), "EU")
#' # membership is a function of time
#' in_group("United Kingdom", "EU", as_of = 2016)
#' in_group("United Kingdom", "EU", as_of = 2021)
#' # one date per row, as a panel needs
#' in_group(c("GBR", "GBR"), "EU", origin = "iso3c", as_of = c(2016, 2021))
in_group <- function(x, group, origin = "country.name", as_of = NULL) {
  if (length(group) != 1L) wdj_abort("{.arg group} must be a single group name.")
  iso <- wdj_to_iso3c(x, origin = origin)
  if (is.null(as_of)) {
    return(iso %in% country_groups(group)$iso3c)
  }
  when <- as_of_dates(as_of, length(iso))
  hist <- countryatlas::country_groups_history
  if (!group %in% hist$group) {
    # An unknown group is refused, and an undated one warned about and
    # answered from the snapshot, by country_groups() itself.
    out <- iso %in% country_groups(group, as_of = Sys.Date())$iso3c
    out[is.na(when)] <- NA
    return(out)
  }
  spells <- hist[hist$group == group, , drop = FALSE]
  if ("status" %in% names(spells)) {
    spells <- spells[spells$status == "member", , drop = FALSE]
  }
  # One interval lookup for the whole vector: each element against the spells
  # of its own country, so a 50,000-row panel is one join, not 50,000 calls.
  rows <- tibble::tibble(.i = seq_along(iso), iso3c = iso, when = when)
  hit <- dplyr::inner_join(rows[!is.na(rows$when), ], spells[, c("iso3c", "from", "to")],
                           by = "iso3c", na_matches = "never",
                           relationship = "many-to-many")
  hit <- hit[hit$from <= hit$when & (is.na(hit$to) | hit$to > hit$when), ]
  out <- seq_along(iso) %in% hit$.i
  out[is.na(when)] <- NA
  out
}

#' Search World Bank indicators
#'
#' `r lifecycle::badge("stable")`
#' A tidy, pipeable wrapper on [WDI::WDIsearch()] for discovering indicator
#' codes.
#'
#' @param pattern A regular expression to search indicator names/codes for.
#' @param field Which field to search: `"name"` (default) or `"indicator"`.
#' @param cache Optional cached `WDIcache()` object; if `NULL`, WDI's bundled
#'   cache is used (no network).
#'
#' @return A tibble of matching `indicator` codes and `name`s.
#' @export
#' @examples
#' \donttest{
#' # Searches WDI's bundled indicator list, so this needs no connection.
#' wdi_search("CO2 emissions")
#' }
wdi_search <- function(pattern, field = c("name", "indicator"), cache = NULL) {
  field <- rlang::arg_match(field)
  # `field` was the only argument checked. A non-string `pattern` went straight
  # into the regex and matched *something*: wdi_search(1) returned 10,125 rows
  # and wdi_search(NA) the whole 29,495-row catalogue, both silently, while an
  # empty one leaked base R's "invalid 'pattern' argument".
  check_string(pattern, "pattern")
  # `cache` is a WDIcache() object, so a logical or a string reached WDI and
  # failed on "$ operator is invalid for atomic vectors".
  if (!is.null(cache) && !is.list(cache)) {
    wdj_abort(c(
      "{.arg cache} must be a {.fn WDI::WDIcache} object, or {.code NULL}.",
      "x" = "Got {.cls {class(cache)[1]}}.",
      "i" = "{.code NULL} uses the cache bundled with {.pkg WDI}, offline."
    ))
  }
  res <- WDI::WDIsearch(string = pattern, field = field, short = TRUE,
                        cache = cache)
  if (is.null(dim(res))) {
    res <- matrix(res, ncol = 2, dimnames = list(NULL, c("indicator", "name")))
  }
  tibble::as_tibble(res)
}
