# Data sources beyond the World Bank ---------------------------------------------
#
# The ISO spine is source-agnostic by design, but until now only WDI was wired.
# The fix is a contract, not N bespoke fetchers: register_country_source() lets
# any provider -- including the several that are not on CRAN, and any internal or
# proprietary feed -- become a first-class source without the package depending
# on it. Four built-in adapters ship for discoverability.
#
# The differentiating verb is compare_sources(). Anyone can call owidR. What
# nobody does is tell you that OWID and the World Bank disagree about GDP per
# capita for fourteen countries because of different vintages, PPP bases or
# territorial definitions. On the ISO spine that comparison is one join, and it
# is exactly the class of quiet error this package exists to prevent.

# The registry. An environment rather than a list so registration from a user's
# .Rprofile or another package persists for the session.
the_sources <- new.env(parent = emptyenv())

#' Register a data source on the country spine
#'
#' `r lifecycle::badge("stable")`
#' Teach `countryatlas` where to get indicators from. A source is a name plus a
#' `fetch` function; once registered it works with [fetch_indicator()],
#' [add_indicator()] and [compare_sources()] exactly like the built-in ones.
#'
#' This is deliberately a registry rather than more `Suggests`. It means a
#' provider with no CRAN package -- V-Dem, the IMF, the World Inequality
#' Database -- is reachable without this package depending on anything, and it
#' means an internal or proprietary feed is a first-class citizen.
#'
#' @param name Short source name, used everywhere else (e.g. `"wdi"`).
#' @param fetch A function `(indicator, countries, years)` returning a tidy data
#'   frame. See the contract below.
#' @param meta Optional one-line description of the provider.
#' @param citation Optional citation string; surfaced by [country_sources()] so
#'   users can credit the data.
#' @param key_col The country-key column `fetch` returns (default `"iso3c"`).
#'   A column *name*, not a coding scheme.
#' @param key_type How to read that column: any [countrycode::countrycode()]
#'   origin scheme (default `"iso3c"`). Set it to `"country.name"` for a source
#'   keyed on country names.
#' @param cache Whether results should be memoised for the session
#'   (default `TRUE`).
#'
#' @return Invisibly, the source name.
#'
#' @section The fetch contract:
#' `fetch(indicator, countries, years)` must return a data frame with:
#' * a country key column (named `key_col`, holding `key_type` values --
#'   normally an `iso3c` column of `iso3c` codes),
#' * a `year` column (integer) *if* the data is a panel,
#' * one column per requested indicator, named after the indicator, and
#' * one row per key -- `iso3c` for a cross-section, `iso3c` and `year` for a
#'   panel.
#'
#' The key has to be unique because [add_indicator()] joins on it: a repeated
#' key multiplies the caller's rows, so it is reported rather than joined in
#' silence. Aggregate before returning if the provider serves several rows per
#' country-year.
#'
#' `countries` is a character vector of `iso3c` codes or `NULL` for all;
#' `years` is a numeric vector or `NULL` for the provider's default. Returning
#' extra columns is fine -- they travel through. Anything the provider cannot
#' serve should come back as `NA`, not as a missing row, wherever that is
#' cheap to arrange.
#'
#' @seealso [country_sources()], [fetch_indicator()], [compare_sources()]
#' @export
#' @examples
#' # A trivial in-memory source
#' register_country_source(
#'   "demo",
#'   fetch = function(indicator, countries = NULL, years = NULL) {
#'     data.frame(iso3c = c("USA", "FRA"), year = 2020L, demo_value = c(1, 2))
#'   },
#'   meta = "A toy source for the examples"
#' )
#' country_sources()
#' fetch_indicator("demo", "demo_value")
#'
#' # Registering is permanent for the session, so example() would leave "demo"
#' # and "demo_named" in the registry and country_sources() would report
#' # different rows afterwards. Clean up at the end -- see the last lines.
#'
#' # A source keyed on country names rather than codes: `key_col` says which
#' # column holds the key, `key_type` says how to read it.
#' register_country_source(
#'   "demo_named",
#'   fetch = function(indicator, countries = NULL, years = NULL) {
#'     data.frame(country = c("United States", "Japan"), year = 2020L,
#'                demo_value = c(3, 4))
#'   },
#'   key_col = "country", key_type = "country.name",
#'   meta = "A toy name-keyed source"
#' )
#' fetch_indicator("demo_named", "demo_value")
#'
#' # Leave the registry as it was found.
#' remove_country_source(c("demo", "demo_named"))
register_country_source <- function(name, fetch, meta = NULL, citation = NULL,
                                    key_col = "iso3c", key_type = "iso3c",
                                    cache = TRUE) {
  check_string(name, "name")
  # See abort_bare_column(): `key_col` takes a column name as a string.
  key_col_expr <- substitute(key_col)
  key_col <- tryCatch(force(key_col), error = function(e) {
    abort_bare_column(key_col_expr, "key_col", e)
  })
  check_string(key_col, "key_col")
  check_string(key_type, "key_type")
  check_bool(cache, "cache")
  if (!is.function(fetch)) {
    wdj_abort(c("{.arg fetch} must be a function.",
                "x" = "Got {.cls {class(fetch)[1]}}.",
                "i" = "See the {.strong fetch contract} in
                       {.help countryatlas::register_country_source}."))
  }
  if (!is.null(meta)) check_string(meta, "meta")
  if (!is.null(citation)) check_string(citation, "citation")
  # Fail where the mistake was made. Left to fetch time, a bad scheme surfaced
  # only once a request had already been paid for, and pointed at
  # fetch_indicator() rather than at this call.
  wdj_to_iso3c("France", origin = key_type, call = rlang::caller_env(),
               arg = "key_type")
  # Re-registering a name replaces the source, so its memoised answers describe
  # a fetch function that no longer exists. The cache key hashes the indicator,
  # countries and years but not `fetch`, so correcting a broken adapter and
  # registering it again kept serving the broken result -- which is precisely
  # what someone developing an adapter does, over and over, in one session.
  drop_source_memo(name)
  assign(name, list(name = name, fetch = fetch, meta = meta,
                    citation = citation, key_col = key_col,
                    key_type = key_type, cache = cache),
         envir = the_sources)
  invisible(name)
}

#' Remove a registered data source
#'
#' `r lifecycle::badge("stable")`
#' The counterpart to [register_country_source()]. Registering is permanent for
#' the session, so without this there was no way to undo one -- which made any
#' code that registers a source (an example, a test, an exploratory script)
#' leave the registry permanently changed, and [country_sources()] report
#' different rows afterwards.
#'
#' The five built-in sources cannot be removed: they are what the package
#' documents, and dropping one would make `?fetch_indicator` wrong. Pass
#' `cache = FALSE` to a fetch instead if you want to bypass one.
#'
#' @param source One or more source names, as given to
#'   [register_country_source()].
#' @return The names actually removed, invisibly.
#' @seealso [register_country_source()], [country_sources()]
#' @export
#' @examples
#' register_country_source("scratch", function(indicator, ...) NULL)
#' "scratch" %in% country_sources()$source
#' remove_country_source("scratch")
#' "scratch" %in% country_sources()$source
remove_country_source <- function(source) {
  if (!is.character(source) || !length(source)) {
    wdj_abort(c(
      "{.arg source} must be one or more source names.",
      "x" = "Got {.obj_type_friendly {source}}."
    ))
  }
  builtin <- c("wdi", "owid", "eurostat", "oecd", "comtrade", "imf", "ilo")
  protected <- intersect(source, builtin)
  if (length(protected)) {
    wdj_abort(c(
      "{cli::qty(length(protected))}Cannot remove the built-in
       source{?s} {.val {protected}}.",
      "i" = "They are what {.fn fetch_indicator} documents. Only sources you
             registered yourself can be removed."
    ))
  }
  present <- source[vapply(source, exists, logical(1),
                           envir = the_sources, inherits = FALSE)]
  unknown <- setdiff(source, present)
  if (length(unknown)) {
    wdj_warn(c(
      "{cli::qty(length(unknown))}No registered source{?s}
       named {.val {unknown}}.",
      "i" = "Registered: {.val {sort(ls(the_sources))}}."
    ))
  }
  for (nm in present) {
    # The memoised answers go with it: leaving them behind means re-registering
    # the same name later serves results from a fetch function that no longer
    # exists -- the case register_country_source() already guards.
    drop_source_memo(nm)
    rm(list = nm, envir = the_sources)
  }
  invisible(present)
}

#' The registered data sources
#'
#' `r lifecycle::badge("stable")`
#' What [fetch_indicator()] can reach, whether each one's backing package is
#' actually installed, and how to cite it.
#'
#' @return A tibble: `source`, `meta`, `key_col`, `key_type`, `cache`,
#'   `available` (is the
#'   backing package installed?) and `citation`.
#' @seealso [register_country_source()], [fetch_indicator()]
#' @export
#' @examples
#' country_sources()
country_sources <- function() {
  nms <- sort(ls(the_sources))
  if (!length(nms)) {
    return(tibble::tibble(source = character(0), meta = character(0),
                          key_col = character(0), key_type = character(0),
                          cache = logical(0),
                          available = logical(0), citation = character(0)))
  }
  rows <- lapply(nms, function(n) {
    s <- get(n, envir = the_sources)
    tibble::tibble(
      source = s$name, meta = s$meta %||% NA_character_, key_col = s$key_col,
      key_type = s$key_type %||% "iso3c",
      cache = s$cache, available = source_available(s$name),
      citation = s$citation %||% NA_character_
    )
  })
  dplyr::bind_rows(rows)
}

# Is the backing package for a built-in source installed? A user-registered
# source has no package to check, so it is always available.
#
# pkg_installed() rather than has_pkg(): country_sources() reports on every
# source at once and calls none of them, so loading five namespaces to answer a
# question about installation is both wasteful and -- for comtradr, which
# creates a cache directory in .onLoad -- a write to the user's home filespace.
source_available <- function(name) {
  # OWID, the OECD, the IMF and the ILO need nothing installed: their APIs are
  # read with the package's own client.
  pkg <- switch(name, wdi = "WDI", eurostat = "eurostat",
                comtrade = "comtradr", NULL)
  if (is.null(pkg)) TRUE else pkg_installed(pkg)
}

get_source <- function(source, call = rlang::caller_env()) {
  check_string(source, "source", call = call)
  if (!exists(source, envir = the_sources, inherits = FALSE)) {
    known <- sort(ls(the_sources))
    wdj_abort(c(
      "Unknown source {.val {source}}.",
      "i" = "Registered: {.val {known}}.",
      "*" = "Add your own with {.fn register_country_source}."
    ), call = call)
  }
  get(source, envir = the_sources)
}

#' Fetch an indicator from any registered source
#'
#' `r lifecycle::badge("stable")`
#' One verb, many providers. Whatever the source, the result comes back on the
#' ISO spine: `iso3c`, `year` where the data is a panel, and one column per
#' indicator.
#'
#' @param source A registered source name (see [country_sources()]).
#' @param indicator Indicator code(s). Name the vector to rename the columns,
#'   as in [world_data()]: `c(gdp = "NY.GDP.PCAP.KD")`.
#' @param countries Optional `iso3c` vector; `NULL` (default) for all.
#' @param years Optional numeric year vector; `NULL` for the provider's default.
#' @param vintage For `source = "wdi"`, the release of the World Development
#'   Indicators to read; see [world_data()]. Other sources have no releases to
#'   pin and refuse it.
#' @param ... Passed to the source's own `fetch` function.
#'
#' @return A tibble keyed on `iso3c` (and `year`, for a panel), with a record
#'   of where each indicator column came from; see [source_info()].
#' @seealso [add_indicator()], [compare_sources()], [country_sources()]
#' @export
#' @examples
#' \dontrun{
#' fetch_indicator("wdi", c(gdp = "NY.GDP.PCAP.KD"), years = 2020)
#' fetch_indicator("owid", "life-expectancy", years = 2020)
#' }
fetch_indicator <- function(source, indicator, countries = NULL, years = NULL,
                            vintage = NULL, ...) {
  s <- get_source(source)
  check_indicator(indicator)
  if (!is.null(vintage) && !identical(source, "wdi")) {
    wdj_abort(c(
      "{.arg vintage} applies only to {.code source = \"wdi\"}.",
      "i" = "The World Bank is the one provider whose past releases this
             package can read back."
    ))
  }
  vintage <- wb_vintage_id(vintage)
  if (!is.null(countries)) {
    countries <- wdj_to_iso3c(countries, origin = "iso3c")
    countries <- unique(stats::na.omit(countries))
  }
  # lo = 1500: this is the generic extension point, so the bound is only a
  # plausibility check. A registered historical source may legitimately ask for
  # 1850; the World Bank's 1960 floor belongs to the WDI adapter.
  if (!is.null(years)) years <- validate_years(years, lo = 1500L)

  # `cache` was stored in the registry and reported by country_sources(), but
  # nothing ever read it -- the documented "results should be memoised for the
  # session" simply did not happen, in either direction. Memoise here, keyed on
  # everything that can change the answer.
  # The source name stays in plaintext so clear_country_cache(source = ) can
  # drop just that source's entries without unhashing anything.
  key <- if (isTRUE(s$cache)) {
    paste0(source, "\r", rlang::hash(list(indicator, countries, years, vintage,
                                          list(...))))
  } else NULL
  hit <- if (is.null(key)) NULL else .wdj_state$source_memo[[key]]
  # The built-in adapters also persist to disk, one directory per source, so
  # an OWID or OECD answer survives the session as the World Bank's always
  # has. A user's source stays session-only: its fetch function can change
  # between sessions and the key cannot see that.
  disk <- if (!is.null(key) && is.null(hit) && source %in% DISK_SOURCES) {
    wdj_disk_cache(source)
  }
  dkey <- if (!is.null(disk)) {
    rlang::hash(list("countryatlas-4", source, indicator, countries, years,
                     vintage, list(...)))
  }
  if (!is.null(disk)) {
    got <- tryCatch(disk$get(dkey), error = function(e) cachem::key_missing())
    if (!cachem::is.key_missing(got)) hit <- got
  }
  out <- if (!is.null(hit)) hit else {
    # The return value is checked thoroughly below, but the call itself was
    # not. An adapter that failed re-raised its own bare error -- "provider is
    # down" with nothing to say which source produced it -- and one written
    # with the wrong signature surfaced R's "unused arguments (countries =
    # countries, years = years)", naming neither the source nor the documented
    # arity. Both are exactly what someone developing an adapter hits, and
    # both are the one place the package knows which source it just called.
    tryCatch(
      if (is.null(vintage)) {
        s$fetch(indicator = indicator, countries = countries, years = years, ...)
      } else {
        s$fetch(indicator = indicator, countries = countries, years = years,
                vintage = vintage, ...)
      },
      error = function(e) {
        msg <- conditionMessage(e)
        if (grepl("unused argument", msg, fixed = TRUE)) {
          wdj_abort(c(
            "Source {.val {source}} does not take the arguments it is called with.",
            "x" = "{msg}",
            "i" = "A {.arg fetch} function must accept
                   {.code indicator}, {.code countries} and {.code years}. See
                   the {.strong fetch contract} in
                   {.help countryatlas::register_country_source}."
          ), call = verb_env())
        }
        # "{msg}", not msg: a bullet is a cli template, so a brace in the
        # provider's own message would be interpolated (the same trap
        # wdj_lapply() documents for worker errors).
        wdj_abort(c(
          "Source {.val {source}} failed while fetching {.val {indicator}}.",
          "x" = "{msg}",
          "i" = "The failure is the source's own, not
                 {.pkg countryatlas}'s. {.fn country_sources} lists what is
                 registered."
        ), call = verb_env())
      })
  }
  if (!is.data.frame(out)) {
    wdj_abort(c(
      "Source {.val {source}} returned {.cls {class(out)[1]}}, not a data frame.",
      "i" = "See the {.strong fetch contract} in
             {.help countryatlas::register_country_source}."
    ))
  }
  # Read before as_tibble(), which keeps no attribute it does not know.
  info <- attr(out, "countryatlas_sources")
  out <- tibble::as_tibble(out)
  if (!s$key_col %in% names(out)) {
    wdj_abort(c(
      "Source {.val {source}} returned no {.field {s$key_col}} column.",
      "i" = "Columns were {.val {names(out)}}."
    ))
  }
  # Standardise even when the source declares key_type = "iso3c": that is the
  # source's claim, not a guarantee, and this is the public extension point.
  # Trusting it let lowercase codes ("usa") through unchanged, kept a factor a
  # factor, and passed numeric UN M49 codes (840) along as numbers -- each
  # producing a frame that silently matched nothing downstream. wdj_to_iso3c()
  # is a no-op on codes that are already right.
  raw_key <- out[[s$key_col]]
  # origin = key_type, not key_col. key_col is a column *name*, and feeding it
  # to countrycode as a coding scheme meant the only registrations that worked
  # were the ones whose column happened to be named after a scheme: all five
  # builtins use the "iso3c" default, which short-circuits before countrycode,
  # so nothing here ever exercised it, and the first source registered with
  # key_col = "country" died inside countrycode() on an `origin` the caller
  # never passed.
  out$iso3c <- wdj_to_iso3c(raw_key, origin = s$key_type %||% "iso3c")
  # Standardisation can also *merge* keys: "United States" and "USA" both reach
  # USA, and add_indicator() then joins that twice, so a caller's two-row frame
  # came back with three rows and one country holding two different values --
  # silently, because dplyr only warns on many-to-many, not one-to-many.
  # join_world() has warned about exactly this since it gained
  # warn_key_collapse(); the source adapters never did.
  collapsed <- warn_key_collapse(
    raw_key, out$iso3c, sprintf("source %s", encodeString(source, quote = '"')),
    s$key_col, "iso3c",
    hint = "Aggregate the source's rows to one per country;
            {.fn add_indicator} refuses to join a repeated key."
  )
  # warn_key_collapse() above only sees a code reached from *more than one*
  # raw value -- that is what it is for. A source that simply returns the same
  # key twice collapses nothing, so it said nothing, and add_indicator()'s join
  # fanned the caller's frame out anyway: two rows in, three out, one country
  # holding two different values. Check the standardised key itself, which
  # catches both shapes.
  # Skip whatever the collapse check just reported: a collapsed key is also a
  # repeated one, so counting it here as well warned twice about one problem.
  key_cols <- c("iso3c", if ("year" %in% names(out)) "year")
  countable <- !is.na(out$iso3c) & !(out$iso3c %in% collapsed)
  n_dup <- sum(duplicated(out[countable, key_cols, drop = FALSE]))
  if (n_dup) {
    wdj_warn(c(
      "Source {.val {source}} returned {n_dup} duplicate key row{?s}.",
      "*" = "Keyed on {.field {key_cols}}.",
      "i" = "Aggregate the source's rows to one per key;
             {.fn add_indicator} refuses to join a repeated key."
    ), class = "countryatlas_duplicate_key")
  }
  unresolved <- unique(as.character(raw_key)[is.na(out$iso3c) & !is.na(raw_key)])
  if (length(unresolved)) {
    # Silent NA keys are the failure this whole function exists to prevent: the
    # rows survive, join to nothing, and read as "the provider has no data".
    wdj_warn(c(
      "Source {.val {source}} returned {length(unresolved)} value{?s} that
       {?is/are} not usable as {.field {s$key_col}}.",
      "*" = "{.val {utils::head(unresolved, 6)}}",
      "i" = "Those rows carry {.val NA} for {.field iso3c} and will not join.",
      if (identical(s$key_type %||% "iso3c", "iso3c")) {
        c("i" = "This source is registered as {.code key_type = \"iso3c\"}. If
                 {.field {s$key_col}} holds country names, register it with
                 {.code key_type = \"country.name\"}.")
      }
    ), class = "countryatlas_bad_key")
  }
  # read_year(), not as.integer(): this is the public extension point, so
  # the year is whatever a third-party fetch function returned. as.integer()
  # read a Date as its day count and a "2020-Q1" as NA, both without comment.
  if ("year" %in% names(out)) out$year <- read_year(out$year, "Source {.val {source}}")
  # A source that says nothing about its columns still gets a record: which
  # source, which code, when, and its registered citation.
  if (is.null(info)) {
    cols <- intersect(names(indicator) %||% unname(indicator), names(out))
    codes <- unname(indicator)[match(cols, names(indicator) %||% unname(indicator))]
    info <- source_info_rows(cols, source = source, indicator = codes,
                             fetched_at = format(Sys.Date()),
                             citation = s$citation %||% NA_character_)
  }
  out <- set_source_info(out, info)
  # Only a non-empty answer is worth remembering: an empty one is as likely to
  # be a failed request as a real "no observations", and it is cheap to retry.
  if (!is.null(key) && nrow(out)) {
    if (is.null(.wdj_state$source_memo)) .wdj_state$source_memo <- list()
    .wdj_state$source_memo[[key]] <- out
    if (!is.null(disk)) try(disk$set(dkey, out), silent = TRUE)
  }
  out
}

# The sources whose answers persist on disk, each in its own directory under
# the cache. "wdi" is cached a level down, by indicator, in fetch_wdi().
DISK_SOURCES <- c("owid", "oecd", "imf", "ilo", "eurostat", "comtrade")

#' Fetch an indicator and join it to your data
#'
#' `r lifecycle::badge("stable")`
#' [fetch_indicator()] plus [country_join()] in one step: pull an indicator from
#' any registered source and attach it to a frame you already have, matched on
#' the ISO spine (and on `year` too, when both sides are panels).
#'
#' @param data A frame with `iso3c` (or a country column [join_world()] would
#'   recognise).
#' @param source,indicator,countries,years,... Passed to [fetch_indicator()].
#'   `countries` defaults to the codes already in `data`, so you never have to
#'   restate them. How much that saves depends on the source -- see below.
#'
#' @section How much `countries` actually saves:
#' `countries` bounds the *result*, not necessarily the download. Only some
#' providers accept a country filter in the request:
#'
#' | Source | `countries` reaches the provider? |
#' |---|---|
#' | `comtrade` | yes -- sent as `reporter` |
#' | `wdi` | partly -- the year range is sent, countries are filtered here |
#' | `owid`, `eurostat`, `oecd` | no -- the full dataset is downloaded, then filtered |
#'
#' So `add_indicator(one_row, "owid", "life-expectancy")` still transfers every
#' country and year that dataset holds in order to keep a single value. When
#' that matters, narrow with `years` (which the `wdi` and `comtrade` adapters do
#' push down), or fetch once into a variable and reuse it rather than calling
#' this per subset. The on-disk cache means a repeated `wdi` fetch is free;
#' the other sources are memoised for the session only.
#'
#' @return `data` with the indicator column(s) added.
#' @seealso [fetch_indicator()], [country_join()]
#' @export
#' @examples
#' \dontrun{
#' world_snapshot$countries |>
#'   add_indicator("wdi", c(unemployment = "SL.UEM.TOTL.ZS"), years = 2020)
#' }
add_indicator <- function(data, source, indicator, countries = NULL,
                          years = NULL, ...) {
  if (!"iso3c" %in% names(data)) {
    wdj_abort(c(
      "{.arg data} must contain an {.field iso3c} column.",
      "i" = "Standardise first with {.fn standardize_country} or {.fn join_world}."
    ))
  }
  countries <- countries %||% unique(stats::na.omit(data$iso3c))
  new <- fetch_indicator(source, indicator, countries = countries,
                         years = years, ...)
  carry_year <- FALSE
  by <- if (all(c("year", "iso3c") %in% names(data)) && "year" %in% names(new)) {
    # The fetched year is an integer (read_year()), so a character one on the
    # caller's side failed on dplyr's "Can't join `x$year` with `y$year` due
    # to incompatible types", the join per_capita() and deflate() guard.
    check_numeric_col(data, "year")
    c("iso3c", "year")
  } else {
    # A panel joined to a single-year fetch would fan out; drop the fetch's year
    # column instead so the value is broadcast, which is what the caller means.
    # But only when there really is one year. Dropping it unconditionally meant
    # a cross-section joined to a three-year fetch came back with three rows
    # per country -- the same `gdp` repeated against values whose year had just
    # been deleted, so nothing said which year any of them was. The keys never
    # collapse here, so the collapse check cannot see it either.
    if ("year" %in% names(new)) {
      yrs <- unique(stats::na.omit(new$year))
      if (length(yrs) <= 1L) new$year <- NULL else carry_year <- TRUE
    }
    "iso3c"
  }
  # Drop the source's own key column too. The setdiff named only "iso3c", so a
  # source keyed on any other column handed that raw column to the caller as
  # though it were requested data -- a stray `country` column appearing in a
  # frame that already had iso3c. Invisible while every builtin used the
  # "iso3c" default.
  key_col <- tryCatch(get_source(source)$key_col, error = function(e) NULL)
  add_cols <- setdiff(names(new),
                      c(by, "iso3c", if (!carry_year) "year", key_col))
  if (carry_year) {
    wdj_warn(c(
      "Source {.val {source}} returned {length(yrs)} years and {.arg data} has
       no {.field year} column, so {.arg data} gains a row per year.",
      "i" = "Pass {.arg years} to ask for one year, or add a {.field year}
             column to {.arg data} to join on it."
    ), class = "countryatlas_year_fanout")
  }
  warn_overwrite(data, add_cols)
  # Actually overwrite, which is what that warning promises. left_join() instead
  # suffixes both sides to `x.x` and `x.y`, so a caller whose frame already held
  # the indicator name got neither the column they asked for nor the one they
  # had -- and were advised to "rename them first to keep the original values"
  # by a message describing a mechanism that was not running.
  clash <- intersect(add_cols, names(data))
  if (length(clash)) {
    data <- data[, setdiff(names(data), clash), drop = FALSE]
  }
  # A source that repeats a key would fan the caller's frame out: one row in,
  # two out, one country holding two values. fetch_indicator() has already
  # warned about the repeat; joining anyway is what that warning was about, so
  # refuse here and say which keys, rather than let the join's own
  # relationship check fail with dplyr's wording.
  key_cols <- c(by, if (carry_year) "year")
  dup <- duplicated(new[, key_cols, drop = FALSE]) & !is.na(new$iso3c)
  if (any(dup)) {
    keys <- unique(do.call(paste, c(unname(as.list(
      new[dup, key_cols, drop = FALSE])), sep = " ")))
    wdj_abort(c(
      "Source {.val {source}} returned more than one row for
       {length(keys)} key{?s}, so {.fn add_indicator} cannot add {?it/them}
       without repeating rows of {.arg data}.",
      "*" = "{.val {utils::head(keys, 5)}}",
      "i" = "Aggregate the source to one row per {.field {key_cols}} first."
    ), class = "countryatlas_many_to_many")
  }
  # A multi-year fetch onto a cross-section fans out by design, announced
  # above as countryatlas_year_fanout; every other shape is a lookup.
  out <- dplyr::left_join(data, new[, unique(c(by, add_cols)), drop = FALSE],
                          by = by, na_matches = "never",
                          relationship = if (carry_year) "many-to-many" else
                            "many-to-one")
  out <- carry_source_info(out, data, new)
  # A key that is not standardised matches nothing, so the indicator arrives as
  # a column of pure NA -- which reads as "the provider has no data" rather than
  # "the join failed". Only worth saying when the fetch itself returned rows.
  if (nrow(new) && length(add_cols) &&
      !any(vapply(add_cols, function(cl) any(!is.na(out[[cl]])), logical(1)))) {
    wdj_warn(c(
      "{.arg source} returned {nrow(new)} row{?s}, none of which joined to
       {.arg data}.",
      "x" = "{length(add_cols)} added column{?s} came back entirely
             {.val {NA}}: {.val {add_cols}}.",
      "i" = "Check that {.field iso3c} is standardised;
             {.fn standardize_country} normalises case and whitespace."
    ))
  }
  out
}

#' Do two sources agree?
#'
#' `r lifecycle::badge("stable")`
#' Fetch the same indicator from several providers and put the answers side by
#' side. Sources disagree more often than people expect -- different vintages,
#' PPP bases, territorial definitions, revision schedules -- and on the ISO spine
#' the comparison is one join. This is the verb that turns "I used OWID" into "I
#' used OWID, and here is where it differs from the World Bank".
#'
#' @param indicator Either one indicator code used for every source, or a named
#'   character vector giving each source its own code:
#'   `c(wdi = "SP.DYN.LE00.IN", owid = "life-expectancy")`.
#' @param sources Source names to compare (default `c("wdi", "owid")`).
#' @param year A single year.
#' @param countries Optional `iso3c` subset.
#' @param tolerance Relative difference above which a country counts as a
#'   disagreement (default `0.05`, i.e. 5%).
#' @param allow_unit_mismatch Compare anyway when the sources state different
#'   units (default `FALSE`). See below.
#'
#' @return A tibble with one row per country: the value from each source,
#'   `n_sources` (how many reported it), `rel_diff` (max relative spread) and
#'   `disagrees`. The correlation, coverage and disagreement summary is attached
#'   as the `"countryatlas_source_summary"` attribute, with each source's
#'   stated unit.
#'
#' @section Different units are not a disagreement:
#' GDP per capita in constant 2015 US dollars and in current international
#' dollars differ for every country, and calling that a disagreement between
#' the sources would be wrong. Each fetch records the unit its provider states
#' (see [source_info()]); when two of them state different units the
#' comparison is refused with class `countryatlas_unit_mismatch`, naming them.
#' Pass `allow_unit_mismatch = TRUE` to compare anyway -- a ratio that is
#' constant across countries can still be worth seeing -- and read
#' `rel_diff` accordingly. A source that states no unit is not checked.
#'
#' @seealso [fetch_indicator()], [country_sources()]
#' @export
#' @examples
#' \dontrun{
#' cmp <- compare_sources(c(wdi = "SP.DYN.LE00.IN", owid = "life-expectancy"),
#'                        sources = c("wdi", "owid"), year = 2020)
#' attr(cmp, "countryatlas_source_summary")
#' }
compare_sources <- function(indicator, sources = c("wdi", "owid"), year,
                            countries = NULL, tolerance = 0.05,
                            allow_unit_mismatch = FALSE) {
  check_bool(allow_unit_mismatch, "allow_unit_mismatch")
  if (missing(year)) wdj_abort("{.arg year} is required.")
  year <- validate_years(year, lo = 1500L)
  if (length(year) != 1L) {
    wdj_abort("{.arg year} must be a single year; got {length(year)}.")
  }
  check_number(tolerance, "tolerance", lo = 0)
  if (length(sources) < 2L) {
    wdj_abort("{.arg sources} must name at least two sources to compare.")
  }
  # A repeated name made two columns called the same thing, which the join
  # suffixed apart, and the comparison then died on vctrs' "Columns `wdi` and
  # `wdi` don't exist" -- naming columns, not the argument that caused them.
  if (!is.character(sources) || anyNA(sources) || anyDuplicated(sources)) {
    wdj_abort(c(
      "{.arg sources} must be distinct source names.",
      "x" = "Got {.val {sources}}.",
      "i" = "{.fn country_sources} lists what is registered."
    ))
  }
  codes <- if (!is.null(names(indicator))) {
    missing_src <- setdiff(sources, names(indicator))
    if (length(missing_src)) {
      wdj_abort(c("{.arg indicator} names no code for {.val {missing_src}}.",
                  "i" = "Give every source a code, or pass a single unnamed code."))
    }
    indicator[sources]
  } else {
    # The named branch above already tells callers to "pass a single unnamed
    # code", but nothing enforced it: an unnamed vector was silently truncated
    # to its first element and broadcast to every source. That is the worst
    # possible failure for this verb -- it then compares a code against itself
    # and reports the sources as agreeing perfectly.
    if (length(indicator) != 1L) {
      wdj_abort(c(
        "An unnamed {.arg indicator} must be a single code, used for every
         source.",
        "x" = "Got {length(indicator)}: {.val {indicator}}.",
        "i" = "To give each source its own code, name them:
               {.code c({sources[1]} = \"...\", {sources[2]} = \"...\")}."
      ))
    }
    stats::setNames(rep(indicator[1], length(sources)), sources)
  }

  units <- stats::setNames(rep(NA_character_, length(sources)), sources)
  vals <- lapply(sources, function(s) {
    d <- fetch_indicator(s, stats::setNames(codes[[s]], s), countries = countries,
                         years = year)
    info <- source_info(d)
    # The unit of the column compared: the source's own name for it, or, for
    # a source that kept the provider's code as the column name, the code.
    # A record whose column has changed no longer vouches for its unit.
    unit_of <- function(col) {
      i <- match(col, info$column)
      if (!nrow(info) || is.na(i) || isTRUE(info$modified[i])) NA_character_ else
        info$unit[i]
    }
    # !is.na() first: read_year() deliberately puts NA in this column for a
    # time value it could not parse, and d[NA, ] appends a row of all-NA --
    # a phantom country with no iso3c that then survived the join into the
    # comparison table.
    if ("year" %in% names(d)) d <- d[!is.na(d$year) & d$year == year, ]
    keep <- intersect(c("iso3c", s), names(d))
    used <- s
    if (!s %in% keep) {
      # A source that renamed the column: take the first non-key numeric one.
      num <- names(d)[vapply(d, is.numeric, logical(1))]
      num <- setdiff(num, c("year"))
      if (!length(num)) {
        wdj_abort("Source {.val {s}} returned no numeric column.",
                  call = verb_env())
      }
      used <- if (codes[[s]] %in% num) codes[[s]] else num[1]
      d[[s]] <- d[[used]]
    }
    # A unit recorded for the column that was compared, whichever name it
    # carries: a registered fetcher states it under its own column name, and
    # reading the record under the source's name found nothing, so two
    # sources in different units were "compared" without a word.
    units[[s]] <<- unit_of(used) %|% unit_of(s)
    # A row whose key did not resolve is not a country to compare, and
    # fetch_indicator() has already named it. Kept, it did three wrong things:
    # distinct() folded several unresolved rows into one and the warning below
    # called that a "duplicate country"; the full join then carried each as
    # an `iso3c = NA` row of the comparison table; and the pair summary
    # counted them in `only_x`/`only_y`, as coverage one source had and the
    # other lacked.
    d <- d[!is.na(d$iso3c), , drop = FALSE]
    # A provider answering twice for one country-year hands back whichever row
    # came first, order-dependently. fetch_wdi() reports exactly this and
    # argues why -- "this is the response of a third party, which is more
    # reason to" -- and this path was silent about the same thing.
    one <- dplyr::distinct(d[, c("iso3c", s)], .data$iso3c, .keep_all = TRUE)
    n_drop <- nrow(d) - nrow(one)
    if (n_drop > 0L) {
      wdj_warn(c(
        "Source {.val {s}} returned {n_drop} duplicate countr{?y/ies} for
         {.val {year}}, now dropped.",
        "i" = "The first row for each country was kept, so the comparison uses
               whichever value the provider listed first."
      ), class = "countryatlas_duplicate_rows")
    }
    one
  })
  out <- Reduce(function(a, b) dplyr::full_join(a, b, by = "iso3c",
                                         na_matches = "never",
                                         relationship = "one-to-one"), vals)
  stated <- units[!is.na(units)]
  if (length(unique(stated)) > 1L) {
    if (!allow_unit_mismatch) {
      wdj_abort(c(
        "The sources state different units, so a difference between them is
         not a disagreement.",
        "*" = "{.val {paste0(names(stated), ': ', stated)}}",
        "i" = "Compare series in the same unit, or pass
               {.code allow_unit_mismatch = TRUE} to compare anyway."
      ), class = "countryatlas_unit_mismatch")
    }
  }

  # No non-numeric guard needed here: the per-source reshape above selects the
  # first *numeric* column and aborts with "returned no numeric column" when
  # there is none, so every column in `sources` is already a number and
  # as.matrix() cannot produce a character matrix. (Reading the abs() below in
  # isolation suggests otherwise -- the guard is 20 lines up, not here.)
  #
  if (!nrow(out)) {
    wdj_warn("No source returned data for {.val {year}}, so there is nothing
              to compare.", class = "countryatlas_no_data")
  }
  mat <- as.matrix(out[, sources, drop = FALSE])
  # An infinite value is not a figure to compare. It made the relative
  # difference NaN, which `disagrees` read as agreement, while `n_sources`
  # counted it as a value. It stays in its column, where it is visible, and
  # is left out of the comparison, which says so.
  for (s in sources) {
    inf <- is.infinite(mat[, s])
    if (any(inf)) {
      wdj_warn(c(
        "Source {.val {s}} returned an infinite value for
         {sum(inf)} countr{?y/ies}, left out of the comparison:",
        "*" = "{.val {utils::head(out$iso3c[inf], 8)}}"
      ), class = "countryatlas_infinite_value")
      mat[inf, s] <- NA_real_
    }
  }
  out$n_sources <- rowSums(!is.na(mat))
  # apply() over no rows returns a bare logical(0), which t() made a 1 x 0
  # matrix, and `rng[, 1]` then died on "subscript out of bounds".
  rng <- if (!nrow(mat)) matrix(NA_real_, 0L, 2L) else t(apply(mat, 1, function(r) {
    r <- r[!is.na(r)]
    if (length(r) < 2L) return(c(NA_real_, NA_real_))
    c(min(r), max(r))
  }))
  denom <- pmax(abs(rng[, 1]), abs(rng[, 2]))
  out$rel_diff <- ifelse(denom > 0, (rng[, 2] - rng[, 1]) / denom, 0)
  out$rel_diff[out$n_sources < 2L] <- NA_real_
  out$disagrees <- !is.na(out$rel_diff) & out$rel_diff > tolerance
  out <- dplyr::arrange(out, dplyr::desc(.data$rel_diff))

  pairs <- utils::combn(sources, 2, simplify = FALSE)
  summ <- dplyr::bind_rows(lapply(pairs, function(pp) {
    # From `mat`, where an infinity is already missing; `out` has since been
    # reordered, which a pair of columns taken together does not mind.
    a <- mat[, pp[1]]; b <- mat[, pp[2]]
    ok <- !is.na(a) & !is.na(b)
    # Pairwise, like every other column in this table. It used to read the
    # row-wise `out$disagrees`, which is the spread across *all* sources: with
    # three or more, a pair that agreed exactly was still counted as disagreeing
    # whenever some third source was the outlier. For two values the global
    # formula reduces to |a - b| / max(|a|, |b|), so the two agree when they
    # should.
    denom_p <- pmax(abs(a), abs(b))
    d <- ifelse(ok & denom_p > 0, abs(a - b) / denom_p, 0)
    tibble::tibble(
      source_x = pp[1], source_y = pp[2], n_both = sum(ok),
      only_x = sum(!is.na(a) & is.na(b)), only_y = sum(is.na(a) & !is.na(b)),
      # A source that reports one value for every country has zero variance, so
      # cor() returns NA *and* warns. The NA is the right answer; the warning is
      # internal noise about a legitimate input, so decide it explicitly.
      correlation = if (sum(ok) > 2L && stats::sd(a[ok]) > 0 && stats::sd(b[ok]) > 0) {
        stats::cor(a[ok], b[ok])
      } else NA_real_,
      n_disagree = sum(ok & d > tolerance, na.rm = TRUE)
    )
  }))
  summ$unit_x <- unname(units[summ$source_x])
  summ$unit_y <- unname(units[summ$source_y])
  attr(out, "countryatlas_source_summary") <- summ
  out
}

# --- built-in adapters ----------------------------------------------------------
#
# Every one of these is a thin reshape onto the spine. We do not reimplement any
# client: the provider's own package does the HTTP and the parsing, and our job
# is the iso3c key, the column naming and the cache.

#' Built-in source adapters
#'
#' Thin wrappers that put a provider's data on the ISO spine. Our World in Data
#' and the OECD are read straight from their public APIs through the package's
#' own HTTP client, with a timeout and bounded retries; Eurostat and UN Comtrade
#' go through their own client packages, which are `Suggests`. All are
#' registered as sources, so the usual route is [fetch_indicator()]`("owid",
#' ...)` rather than calling these directly; they are exported because calling
#' them directly is sometimes what you want.
#'
#' @param indicator Indicator code(s), optionally named to rename the output
#'   columns. For `fetch_owid()`, a grapher chart slug (`"life-expectancy"`),
#'   or `"slug/column"` to take one column of a chart that has several; for
#'   `fetch_oecd()`, an SDMX dataflow, `"AGENCY,DATAFLOW,VERSION"`.
#' @param countries Optional `iso3c` vector.
#' @param years Optional numeric year vector.
#' @param key For `fetch_oecd()`, the SDMX key selecting the series within the
#'   dataflow (`"A..B1GQ_R_GR.."`); see [fetch_sdmx()]. `countries` goes into
#'   its country position, so the OECD filters on its server.
#' @param ... Passed to the underlying client (`fetch_eurostat()`,
#'   `fetch_comtrade()`); `fetch_owid()` and `fetch_oecd()` take nothing more.
#'
#' @return A tibble on the ISO spine: `iso3c`, `year` and one column per
#'   indicator.
#'
#' @section Which provider needs what:
#' | Adapter | Needs | Notes |
#' | --- | --- | --- |
#' | `fetch_owid()` | nothing | OWID's Chart API; `indicator` is a grapher slug, keyed on OWID's ISO codes |
#' | `fetch_oecd()` | nothing | the OECD's SDMX service; `indicator` is a dataflow, `key` selects the series |
#' | `fetch_eurostat()` | `eurostat` | European coverage only; geo codes are harmonised to `iso3c` |
#' | `fetch_comtrade()` | `comtradr` | UN trade flows; needs an API token (see `comtradr::set_primary_comtrade_key()`) |
#'
#' The IMF and the ILO are reachable as `fetch_indicator("imf", flow, key = )`
#' and `fetch_indicator("ilo", flow, key = )`, through [fetch_sdmx()].
#'
#' @section Our World in Data:
#' A chart's data comes from `https://ourworldindata.org/grapher/<slug>.csv`
#' and its metadata -- title, unit, citation, last update -- from the matching
#' `.metadata.json`, which feeds [source_info()]. Rows are keyed on OWID's
#' `code` column, which is ISO 3166-1 alpha-3 for countries; OWID's own
#' aggregates (`OWID_WRL`, the continents, the income groups) are not
#' countries and are dropped, except `OWID_KOS`, which is Kosovo (`XKX`). A
#' chart with several value columns returns them all, named
#' `<indicator>_<column>` (or by OWID's short column names when `indicator` is
#' unnamed), unless `"slug/column"` picks one.
#'
#' @section One row per country and year:
#' Every adapter returns one value per country and year. A response with
#' several different values for one country-year (a Eurostat table broken
#' down by sex and age, a trade table by partner) is refused with class
#' `countryatlas_provider_not_unique`, naming the columns that tell the rows
#' apart, rather than reduced to whichever row came first. Pin them in the
#' request: for Eurostat, `filters = list(sex = "T", age = "TOTAL")` keeps the
#' totals. Rows that repeat the same value collapse, with a message.
#'
#' @section The OECD:
#' OECD.Stat, which the OECD package's client targets, went offline on
#' 2024-07-01, so the 3.0.0 adapter could not return data. The OECD Data
#' Explorer's dataflow ids replace the old dataset codes; find a flow and its
#' key at `https://data-explorer.oecd.org` (its "Developer API" panel shows
#' both). The old codes do not exist anywhere any more.
#'
#' @name source_adapters
#' @seealso [fetch_indicator()], [register_country_source()], [compare_sources()]
#' @examples
#' \dontrun{
#' fetch_owid("life-expectancy", years = 2020)
#' # demo_pjan has one row per sex and age band: pin them to the totals.
#' fetch_eurostat("demo_pjan", years = 2020,
#'                filters = list(sex = "T", age = "TOTAL"))
#' }
NULL

#' @rdname source_adapters
#' @export
fetch_owid <- function(indicator, countries = NULL, years = NULL, ...) {
  check_indicator(indicator)
  warn_adapter_dots(rlang::list2(...), "fetch_owid")
  nms <- names(indicator)
  # The verb's own frame, for the reshape two closures down, where
  # verb_env() would find the outer closure (an error headed `FUN()`).
  verb <- environment()
  frames <- lapply(seq_along(indicator), function(i) {
    spec <- indicator[[i]]
    slug <- sub("/.*$", "", spec)
    col <- if (grepl("/", spec, fixed = TRUE)) sub("^[^/]*/", "", spec) else NULL
    if (!grepl("^[a-z0-9][a-z0-9-]*$", slug)) {
      wdj_abort(c(
        "{.val {spec}} is not an Our World in Data chart slug.",
        "i" = "A slug is the last part of a chart's address, as in
               {.url https://ourworldindata.org/grapher/life-expectancy}."
      ), call = verb_env())
    }
    base <- paste0("https://ourworldindata.org/grapher/", slug)
    res <- tryCatch(
      wdj_http_get(paste0(base, ".csv?v=1&csvType=full&useColumnShortNames=true"),
                   accept = "text/csv"),
      countryatlas_fetch_failed = function(e) e)
    if (inherits(res, "condition")) {
      if (identical(res$status, 404L)) {
        wdj_abort(c(
          "Our World in Data has no chart {.val {slug}}.",
          "i" = "Check the slug at {.url https://ourworldindata.org/charts}."
        ), call = verb_env())
      }
      return(fetch_failed(res, sprintf("Our World in Data chart %s", slug), NULL,
                          call = verb_env()))
    }
    raw <- utils::read.csv(text = http_text(res), check.names = FALSE,
                           stringsAsFactors = FALSE, na.strings = "",
                           encoding = "UTF-8")
    value_cols <- setdiff(names(raw), c("entity", "code", "year", "day"))
    if (!is.null(col)) {
      if (!col %in% value_cols) {
        wdj_abort(c(
          "Chart {.val {slug}} has no column {.val {col}}.",
          "i" = "Its columns are {.val {value_cols}}."
        ), call = verb_env())
      }
      value_cols <- col
    }
    meta <- tryCatch(
      http_json(wdj_http_get(paste0(base, ".metadata.json"),
                             accept = "application/json"),
                simplifyVector = FALSE),
      error = function(e) NULL)
    # The ISO code is the key, not the entity's name: OWID's names are
    # English labels that drift ("Czechia", "Cote d'Ivoire"), while `code` is
    # alpha-3 for every country. OWID_KOS is Kosovo; every other OWID_ code
    # is an aggregate OWID built.
    code <- as.character(raw$code)
    code[code %in% "OWID_KOS"] <- "XKX"
    code[grepl("^OWID_", code)] <- NA
    raw$.wdj_code <- code
    if (!"year" %in% names(raw) && "day" %in% names(raw)) {
      raw$year <- read_year(raw$day, "Our World in Data")
    }
    out_names <- if (length(value_cols) == 1L) {
      nms[i] %||% spec
    } else if (!is.null(nms) && nzchar(nms[i])) {
      paste(nms[i], value_cols, sep = "_")
    } else value_cols
    parts <- lapply(seq_along(value_cols), function(j) {
      adapter_reshape(raw[!is.na(raw$.wdj_code), , drop = FALSE], out_names[j],
                      entity_col = ".wdj_code", year_col = "year",
                      value_col = value_cols[j], countries = countries,
                      years = years, origin = "iso3c", call = verb)
    })
    out <- Reduce(function(a, b) dplyr::full_join(a, b, by = c("iso3c", "year"),
                                                 na_matches = "never",
                                                 relationship = "one-to-one"),
                  parts)
    set_source_info(out, owid_source_info(meta, value_cols, out_names, spec))
  })
  frames <- Filter(Negate(is.null), frames)
  if (!length(frames)) {
    return(tibble::tibble(iso3c = character(), year = integer()))
  }
  out <- Reduce(function(a, b) dplyr::full_join(a, b, by = c("iso3c", "year"),
                                                na_matches = "never",
                                                relationship = "one-to-one"),
                frames)
  do.call(carry_source_info, c(list(out), frames))
}

# The source_info() rows for an OWID chart, from its metadata.json: its
# columns are keyed by display title, each carrying its shortName.
owid_source_info <- function(meta, value_cols, out_names, spec) {
  cols <- if (is.list(meta)) meta$columns else NULL
  by_short <- if (length(cols)) {
    stats::setNames(cols, vapply(cols, function(m) m$shortName %||% "", ""))
  } else list()
  rows <- lapply(seq_along(value_cols), function(j) {
    m <- by_short[[value_cols[j]]] %||% list()
    source_info_rows(
      out_names[j], source = "owid",
      indicator = if (length(value_cols) > 1L) paste0(sub("/.*$", "", spec), "/",
                                                      value_cols[j]) else spec,
      label = m$titleShort %||% (meta$chart$title %||% NA),
      unit = m$unit %||% NA, provider_updated = m$lastUpdated %||% NA,
      fetched_at = format(Sys.Date()), licence = "CC BY 4.0",
      citation = paste0(m$citationShort %||% (meta$chart$citation %||%
                                                "Our World in Data"),
                        ". Retrieved from Our World in Data."))
  })
  dplyr::bind_rows(rows)
}

#' @rdname source_adapters
#' @export
fetch_eurostat <- function(indicator, countries = NULL, years = NULL, ...) {
  check_indicator(indicator)
  need_pkg("eurostat", "for fetch_eurostat()")
  nms <- names(indicator) %||% indicator
  frames <- lapply(seq_along(indicator), function(i) {
    raw <- tibble::as_tibble(eurostat::get_eurostat(indicator[[i]], ...))
    if ("TIME_PERIOD" %in% names(raw)) {
      raw$year <- read_year(raw$TIME_PERIOD, "Eurostat")
    }
    if ("time" %in% names(raw) && !"year" %in% names(raw)) {
      raw$year <- read_year(raw$time, "Eurostat")
    }
    adapter_reshape(raw, nms[[i]], entity_col = "geo", year_col = "year",
                    value_col = "values", countries = countries, years = years,
                    origin = "eurostat", pin = eurostat_pin, call = verb_env())
  })
  Reduce(function(a, b) dplyr::full_join(a, b, by = c("iso3c", "year"),
                                         na_matches = "never",
                                         relationship = "one-to-one"), frames)
}

#' @rdname source_adapters
#' @export
fetch_oecd <- function(indicator, countries = NULL, years = NULL, key = NULL,
                       ...) {
  check_indicator(indicator)
  warn_adapter_dots(rlang::list2(...), "fetch_oecd")
  nms <- names(indicator) %||% indicator
  frames <- lapply(seq_along(indicator), function(i) {
    fetch_sdmx("oecd", stats::setNames(indicator[[i]], nms[[i]]), key = key,
               countries = countries, years = years)
  })
  out <- Reduce(function(a, b) dplyr::full_join(a, b, by = c("iso3c", "year"),
                                                na_matches = "never",
                                                relationship = "one-to-one"),
                frames)
  do.call(carry_source_info, c(list(out), frames))
}

#' @rdname source_adapters
#' @export
fetch_comtrade <- function(indicator, countries = NULL, years = NULL, ...) {
  check_indicator(indicator)
  need_pkg("comtradr", "for fetch_comtrade()")
  # One request per commodity, like the other three adapters. This used to read
  # indicator[[1]] and nothing else, so a two-commodity call quietly returned
  # one column -- against the documented "one column per indicator", and without
  # saying that the rest had been dropped.
  nms <- names(indicator) %||% indicator
  # Resolved at run time, not written as `comtradr::ct_get_data`. `R CMD check`
  # resolves every `pkg::fun` in R/ to confirm the symbol exists, which loads
  # that namespace -- and comtradr's .onLoad creates ~/.cache/R/comtradr, so
  # the check itself wrote into the checking account's home and earned a "new
  # files in some other directories" NOTE before any test or example ran.
  # need_pkg() above has already loaded the namespace by the time we get here,
  # where the write is the user's own doing.
  #
  # The cost is that the symbol's existence is no longer checked statically, so
  # name it in the error if it ever goes away.
  ct_get_data <- tryCatch(
    getExportedValue("comtradr", "ct_get_data"),
    error = function(e) wdj_abort(c(
      "The installed {.pkg comtradr} does not export {.fun ct_get_data}.",
      "i" = "Update {.pkg comtradr}, or fetch the data yourself and use
             {.fn register_country_source}."
    ), call = verb_env())
  )
  frames <- lapply(seq_along(indicator), function(i) {
    raw <- tibble::as_tibble(ct_get_data(
      commodity_code = indicator[[i]],
      reporter = countries %||% "all_countries",
      start_date = if (!is.null(years)) min(years) else NULL,
      end_date = if (!is.null(years)) max(years) else NULL,
      ...
    ))
    ent <- intersect(c("reporter_iso", "reporterISO", "reporter_code"), names(raw))[1]
    val <- intersect(c("primary_value", "primaryValue", "trade_value"), names(raw))[1]
    yr <- intersect(c("period", "ref_year", "refYear"), names(raw))[1]
    # `yr` belongs in this guard alongside the other two: left out, a response
    # with no recognisable year column reached raw[[NA]] and failed with a bare
    # "subscript out of bounds" instead of naming the real problem.
    if (is.na(ent) || is.na(val) || is.na(yr)) {
      wdj_abort(c("comtradr returned an unexpected shape.",
                  "i" = "Columns were {.val {names(raw)}}."), call = verb_env())
    }
    # read_year(), like the other two adapters: comtradr's `period` is a
    # bare year for annual data but YYYYMM for monthly, which `...` can select
    # via frequency = "monthly". as.integer() turned "202001" into the year
    # 202001, and a Date into 18262 -- both silently.
    raw$year <- read_year(raw[[yr]], "Comtrade")
    adapter_reshape(raw, nms[[i]], entity_col = ent, year_col = "year",
                    value_col = val, countries = countries, years = years,
                    origin = "iso3c", call = verb_env())
  })
  Reduce(function(a, b) dplyr::full_join(a, b, by = c("iso3c", "year"),
                                         na_matches = "never",
                                         relationship = "one-to-one"), frames)
}

# Common reshape for the adapters: resolve the provider's entity column to
# iso3c, pick the value column, subset, and name the result after the indicator.
# `pin`, when given, is a function of the response and the columns that vary
# within a country-year, returning the call that pins them (adapter_one_row()).
adapter_reshape <- function(raw, out_name, entity_col, year_col,
                            value_col = NULL, countries = NULL, years = NULL,
                            origin = "country.name", pin = NULL,
                            call = rlang::caller_env()) {
  # Some clients answer a failed request with an empty frame and a message
  # rather than an error -- owidR returns a blank data.table and prints "site
  # may be down" -- which then surfaced here as the baffling "no numeric value
  # column found". Name the real problem.
  if (!nrow(raw)) {
    wdj_abort(c(
      "The provider returned no rows.",
      "i" = "This usually means the request did not reach the service, or the
             indicator code is wrong. Some clients report a failed download as
             an empty result rather than an error.",
      "*" = "Check connectivity and the indicator code, then retry."
    ), call = call)
  }
  if (!entity_col %in% names(raw)) {
    wdj_abort(c("Expected an entity column {.field {entity_col}}.",
                "i" = "Columns were {.val {names(raw)}}."), call = call)
  }
  # Checked like the entity and value columns beside it, and before the value
  # auto-detection below, which excludes the year BY NAME: with year_col absent
  # the setdiff removed nothing, so num[1] picked the provider's real time
  # column and the mapped "indicator" became 2000, 2001, 2002 while `year` came
  # back entirely NA. All four adapters normalise their provider's time column
  # into raw$year before calling, so an absent one means the response changed
  # shape -- the same thing the value-column check below reports.
  if (!year_col %in% names(raw)) {
    wdj_abort(c("Expected a year column {.field {year_col}}.",
                "i" = "Columns were {.val {names(raw)}}."), call = call)
  }
  value_col <- value_col %||% {
    num <- names(raw)[vapply(raw, is.numeric, logical(1))]
    num <- setdiff(num, year_col)
    if (!length(num)) {
      wdj_abort("No numeric value column found in the response.", call = call)
    }
    num[1]
  }
  # The auto-detected branch above can only name a column that exists, but
  # callers also pass value_col outright -- fetch_eurostat() hard-codes
  # "values", fetch_oecd() guesses between "ObsValue" and "obsValue". When the
  # provider changed shape, raw[[value_col]] was NULL and as.numeric(NULL) put a
  # zero-length column into a full-length tibble, failing several frames later
  # with a recycling error that named neither the provider nor the column.
  if (!value_col %in% names(raw)) {
    wdj_abort(c("Expected a value column {.field {value_col}}.",
                "i" = "Columns were {.val {names(raw)}}."), call = call)
  }
  # suppressWarnings deliberately: every OWID/Eurostat response carries
  # aggregate rows ("World", "EU27", "High-income countries") that are not
  # countries and never resolve, so wdj_to_iso3c()'s per-name warning would
  # fire on essentially every call. The cost is that a genuine typo or a
  # provider renaming its entities is swallowed with them -- which is fine
  # while *some* rows survive and the caller can see what came back, but not
  # when none do. That case is caught below.
  iso <- suppressWarnings(wdj_to_iso3c(raw[[entity_col]], origin = origin))
  out <- tibble::tibble(iso3c = iso,
                        year = read_year(raw[[year_col]], "The provider"),
                        .wdj_row = seq_len(nrow(raw)))
  # as.character() first for a factor: as.numeric() on one returns its *level
  # indices*, so a value column of factor("10", "20") became 1, 2 -- silently
  # wrong numbers from the provider. check_numeric_col() rejects a factor
  # outright with exactly this advice ("as.numeric(as.character(x))"), and its
  # comment notes how easily a factor column happens; the same care belongs
  # here, where the column comes from a third party rather than the caller.
  val <- raw[[value_col]]
  if (is.factor(val)) val <- as.character(val)
  num <- suppressWarnings(as.numeric(val))
  # as.numeric() turns text that is not a number into NA without complaint, so
  # a provider answering with "n/a" or ".." -- or renaming a column so the
  # value column now holds a label -- handed back a column of pure NA. That
  # reads as "the provider has no data for these countries", which is a very
  # different thing from "the response was not numeric". Count what the
  # coercion destroyed; a value the provider itself reported as missing is
  # already NA before this and is not counted.
  lost <- sum(!is.na(val) & is.na(num))
  if (lost > 0L) {
    bad <- unique(as.character(val)[!is.na(val) & is.na(num)])
    wdj_warn(c(
      "{lost} value{?s} in the provider's response {?is/are} not numeric and
       {?was/were} dropped.",
      "*" = "{.field {value_col}}: {.val {utils::head(bad, 4)}}",
      "i" = "They arrive as {.val NA}, which is indistinguishable from data the
             provider does not have."
    ), class = "countryatlas_unparsed_values")
  }
  out[[out_name]] <- num
  # Provider aggregates ("EU27", "World") have no iso3c and are not countries.
  unresolved <- unique(as.character(raw[[entity_col]])[is.na(iso)])
  out <- out[!is.na(out$iso3c), ]
  # Nothing resolved at all is never just aggregates: the entity column is the
  # wrong column, or the provider has renamed its entities. Returning an empty
  # frame in silence sent the reader looking at their own indicator code, while
  # the function goes to some trouble to explain an empty *input* a few lines
  # above.
  if (!nrow(out)) {
    wdj_abort(c(
      "None of the {length(unresolved)} entit{?y/ies} in
       {.field {entity_col}} resolved to a country.",
      "*" = "{.val {utils::head(unresolved, 6)}}",
      "i" = "Either {.field {entity_col}} is not the entity column, or the
             provider has changed how it names them. Pass {.arg origin} if they
             are codes rather than names."
    ), class = "countryatlas_no_entities", call = call)
  }
  if (!is.null(countries)) out <- out[out$iso3c %in% countries, ]
  if (!is.null(years)) out <- out[is.na(out$year) | out$year %in% years, ]
  out <- adapter_one_row(out, raw, out_name, year_col, value_col, pin,
                         call = call)
  out$.wdj_row <- NULL
  out
}

# One row per country-year, or an error that says why. That is the contract
# every join downstream relies on, and the adapters used to meet it by keeping
# whichever row sorted first, with a warning. Eurostat's demo_pjan, the
# ?source_adapters example, holds one row per sex and age band, so
# fetch_eurostat("demo_pjan", years = 2020) returned France's women,
# 34,828,670 of 67,473,651, as the country's figure. Rows that agree collapse;
# rows that disagree are refused, naming the columns that tell them apart, as
# sdmx_check_unique() already does for the SDMX providers.
adapter_one_row <- function(out, raw, out_name, year_col, value_col,
                            pin = NULL, call = rlang::caller_env()) {
  key <- paste(out$iso3c, out$year, sep = "\r")
  rep_key <- key %in% key[duplicated(key)]
  if (!any(rep_key)) return(out)
  grp <- split(which(rep_key), key[rep_key])
  # unique() counts NA as a value, so a value beside an NA disagrees too.
  differs <- vapply(grp, function(i) length(unique(out[[out_name]][i])) > 1L,
                    logical(1))
  if (!any(differs)) {
    n_drop <- sum(duplicated(key))
    wdj_inform(
      "The provider repeated {n_drop} country-year row{?s} with the same
       value; one of each is kept.",
      class = "countryatlas_provider_duplicates")
    return(out[!duplicated(key), , drop = FALSE])
  }
  bad <- unlist(grp[differs], use.names = FALSE)
  src <- raw[out$.wdj_row[bad], , drop = FALSE]
  bad_key <- key[bad]
  cand <- setdiff(names(src), c(year_col, value_col, ".wdj_row"))
  vary <- cand[vapply(cand, function(cl) {
    v <- if (is.atomic(src[[cl]])) as.character(src[[cl]]) else
      vapply(src[[cl]], function(z) paste(format(z), collapse = " "), "")
    any(tapply(v, bad_key, function(z) length(unique(z)) > 1L))
  }, logical(1))]
  all_codes <- lapply(vary, function(cl) sort(unique(as.character(src[[cl]]))))
  codes <- lapply(all_codes, utils::head, 5L)
  more <- lengths(all_codes) - lengths(codes)
  n_bad <- sum(differs)
  first <- grp[differs][[1L]]
  example <- sprintf("%s %s", out$iso3c[first[1L]],
                     format(out$year[first[1L]]))
  example_vals <- utils::head(out[[out_name]][first], 4L)
  bullets <- stats::setNames(
    vapply(seq_along(vary), function(j) {
      paste0(sprintf("{.field {vary[[%d]]}}: {.val {codes[[%d]]}}", j, j),
             if (more[j] > 0L) sprintf(" (5 of {lengths(all_codes)[[%d]]} codes)", j)
             else "")
    }, character(1)),
    rep("*", length(vary)))
  pin_code <- if (is.function(pin) && length(vary)) pin(raw, vary)
  wdj_abort(c(
    "The provider returned more than one value for {n_bad}
     country-year{?s}, so {.field {out_name}} would hold an arbitrary one.",
    "x" = "{.val {example}} has {.val {example_vals}}.",
    if (length(vary)) c("i" = "These columns tell the rows apart:", bullets)
    else c("i" = "No column of the response tells the rows apart."),
    "i" = if (!is.null(pin_code)) {
      "Pin them so each country-year has one row: {.code {pin_code}}."
    } else {
      "Narrow the request so each country-year has one row."
    }
  ), class = "countryatlas_provider_not_unique", call = call)
}

# The `filters` argument that pins a Eurostat table to one row per
# country-year: each varying column's total code where the table has one
# (Eurostat writes "T" for both sexes and "TOTAL" for all ages), its first
# code otherwise.
eurostat_pin <- function(raw, vary) {
  totals <- c("T", "TOTAL", "_T", "TOT", "_Z")
  pick <- vapply(vary, function(cl) {
    u <- sort(unique(as.character(raw[[cl]])))
    hit <- intersect(totals, u)
    if (length(hit)) hit[1L] else u[1L]
  }, character(1))
  sprintf("filters = list(%s)",
          paste0(vary, ' = "', pick, '"', collapse = ", "))
}

# The WDI adapter, which is the one that already existed -- expressed through the
# same contract so it is not a special case.
fetch_wdi_source <- function(indicator, countries = NULL, years = NULL,
                             vintage = NULL, ...) {
  years <- years %||% (as.integer(format(Sys.Date(), "%Y")) - 1L)
  out <- fetch_wdi(normalize_indicator(indicator), start = min(years),
                   end = max(years), vintage = vintage, ...)
  info <- attr(out, "countryatlas_sources")
  # The World Bank's own aggregates ("AFE", "ARB", "WLD") carry three-letter
  # codes that are not countries, and every one of them reached
  # fetch_indicator()'s key check, so each call warned that some fifty values
  # were "not usable as iso3c" -- on a correct call, about rows nobody asked
  # for. country_data() has always dropped them; so does the adapter.
  out <- out[!is.na(out$iso3c) & out$iso3c %in% wdj_known_iso3c(), , drop = FALSE]
  if (!is.null(countries)) out <- out[out$iso3c %in% countries, ]
  # min/max is right for the *request* -- the API takes a contiguous range --
  # but `years` is documented as a year vector, and the four other adapters
  # honour it as one (adapter_reshape filters on `year %in% years`). Without
  # the same filter here, years = c(2000, 2020) asked for two years and got
  # twenty-one, so the same argument meant different things depending on which
  # source you named.
  if ("year" %in% names(out)) {
    out <- out[is.na(out$year) | out$year %in% years, , drop = FALSE]
  }
  set_source_info(out, info)
}

# Drop a source's memoised answers. Keys are "<source>\r<hash>", the source
# name kept in plaintext exactly so it can be matched here.
drop_source_memo <- function(source) {
  memo <- .wdj_state$source_memo
  if (length(memo)) {
    .wdj_state$source_memo <-
      memo[names(memo)[!startsWith(names(memo), paste0(source, "\r"))]]
  }
  invisible(NULL)
}

# Registered at load so the built-ins are present without the user doing
# anything. .onLoad lives in countryatlas-package.R and calls this.
register_builtin_sources <- function() {
  register_country_source(
    "wdi", fetch_wdi_source,
    meta = "World Bank World Development Indicators (via WDI)",
    citation = "World Bank. World Development Indicators."
  )
  register_country_source(
    "owid", fetch_owid,
    meta = "Our World in Data (Chart API)",
    citation = "Our World in Data. https://ourworldindata.org"
  )
  register_country_source(
    "eurostat", fetch_eurostat,
    meta = "Eurostat (via eurostat); European coverage only",
    citation = "Eurostat. https://ec.europa.eu/eurostat"
  )
  register_country_source(
    "oecd", fetch_oecd,
    meta = "OECD Data Explorer (SDMX); indicator is a dataflow, key the series",
    citation = "OECD. OECD Data Explorer. https://data-explorer.oecd.org"
  )
  register_country_source(
    "imf", function(indicator, countries = NULL, years = NULL, key = NULL) {
      sdmx_source("imf", indicator, countries, years, key)
    },
    meta = "IMF data portal (SDMX), e.g. WEO and IFS; indicator is a dataflow",
    citation = "International Monetary Fund. https://data.imf.org"
  )
  register_country_source(
    "ilo", function(indicator, countries = NULL, years = NULL, key = NULL) {
      sdmx_source("ilo", indicator, countries, years, key)
    },
    meta = "ILOSTAT (SDMX); indicator is a dataflow, key the series",
    citation = "International Labour Organization. ILOSTAT. https://ilostat.ilo.org"
  )
  register_country_source(
    "comtrade", fetch_comtrade,
    meta = "UN Comtrade bilateral trade (via comtradr); needs an API token",
    citation = "United Nations. UN Comtrade Database."
  )
  invisible(NULL)
}

#' Clear the cached downloads
#'
#' `r lifecycle::badge("stable")`
#' Empties the memoised in-session cache and, optionally, the on-disk one.
#'
#' @section What a global clear releases:
#' Called with no `source`, this also drops the two cached *geometry* backends:
#' the Natural Earth `sf` layer held per scale (tens of megabytes at
#' `scale = "medium"`) and the polygon backend's memoised vertex table (about
#' 98,000 rows per override set). Those are the largest things the package
#' keeps in memory, and in a long-lived process -- a Shiny app or a plumber
#' API -- this is the only way to release them. They rebuild on the next map.
#'
#' Naming a `source` leaves geometry alone, since it is not a data source.
#'
#' @param source Which source's cache to clear, or `NULL` (default) for all.
#'   The built-in sources persist to disk, one directory each under the cache
#'   (`wdi`, `wdi-archive` for pinned World Bank releases, `owid`, `oecd`,
#'   `imf`, `ilo`, `eurostat`, `comtrade`); a source you registered yourself is
#'   memoised for the session only. `"classifications"` removes the fiscal
#'   years [update_classifications()] fetched, which live on disk only, so
#'   whatever `disk` says.
#' @param disk Also delete that source's on-disk entries (default `FALSE`).
#'   Only the cache's own files are removed, and a directory only when that
#'   leaves it empty.
#'
#' @section Where the cache lives:
#' The persistent cache goes in the standard per-user cache location,
#' `tools::R_user_dir("countryatlas", "cache")`. Point it elsewhere with
#' `options(countryatlas.cache_dir = )`, or skip it by passing `cache = FALSE`
#' to [world_data()] or [country_data()]. Under `R CMD check` the whole cache
#' moves to the session temp directory, so a check never writes to the user's
#' file space.
#'
#' Entries expire: a fetch from a current release is dropped once it is 30
#' days old, because providers revise their figures, and past 50 MB per
#' source the least-recently-used entries go first. Adjust either with
#' `options(countryatlas.cache_max_age = )` (seconds) and
#' `options(countryatlas.cache_max_size = )` (bytes). A pinned World Bank
#' release ([wdi_vintages()]) never changes, so its entries never expire.
#'
#' @return Invisibly `TRUE`.
#' @seealso [country_sources()], [fetch_indicator()]
#' @export
#' @examples
#' clear_country_cache()
clear_country_cache <- function(source = NULL, disk = FALSE) {
  check_bool(disk, "disk")
  # Not a data source: the classification rows update_classifications() kept.
  if (identical(source, "classifications")) return(clear_classification_cache())
  if (!is.null(source)) get_source(source)          # validate the name
  # Registered sources memoise into .wdj_state$source_memo, under keys whose
  # first component is the source name; drop this source's entries, or all.
  if (is.null(source)) {
    .wdj_state$source_memo <- list()
    # Geometry is not a data source, so only the global clear touches it.
    clear_geometry_cache()
  } else {
    drop_source_memo(source)
  }
  if (is.null(source) || identical(source, "wdi")) wdi_cache_clear(disk = disk)
  if (isTRUE(disk)) {
    for (sub in intersect(source %||% DISK_SOURCES, DISK_SOURCES)) {
      clear_cache_dir(sub)
    }
    if (is.null(source)) clear_classification_cache()
  }
  invisible(TRUE)
}


# A registered SDMX source: one fetch_sdmx() per requested dataflow, joined.
sdmx_source <- function(provider, indicator, countries, years, key) {
  check_indicator(indicator)
  nms <- names(indicator) %||% indicator
  frames <- lapply(seq_along(indicator), function(i) {
    fetch_sdmx(provider, stats::setNames(indicator[[i]], nms[[i]]), key = key,
               countries = countries, years = years)
  })
  out <- Reduce(function(a, b) dplyr::full_join(a, b, by = c("iso3c", "year"),
                                                na_matches = "never",
                                                relationship = "one-to-one"),
                frames)
  do.call(carry_source_info, c(list(out), frames))
}
