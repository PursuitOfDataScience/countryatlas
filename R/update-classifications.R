# The current fiscal year's classification, between releases --------------------
#
# The bundled income and lending tables end with the last fiscal year a
# release carried (FY2027 ends on 2027-06-30). The World Bank publishes the
# next year's classes on 1 July, and from then on every lookup past the table
# was NA. update_classifications() reads the World Bank's economy list, checks
# it, and keeps the new fiscal year's rows in the package cache, where every
# classification lookup finds them. It runs only when called: no network
# request the user did not ask for.

CLASSIFICATIONS_API <- "https://api.worldbank.org/v2/country?format=json&per_page=400"

# Where the fetched rows live, or NULL when caching is off.
classification_cache_file <- function() {
  root <- wdj_cache_dir()
  if (!length(root) || !nzchar(root)) return(NULL)
  file.path(root, "classifications", "classifications.rds")
}

# The rows update_classifications() wrote, or NULL: read once a session, and
# again whenever the file changes. An unreadable file is ignored, with a word.
cached_classifications <- function() {
  f <- classification_cache_file()
  if (is.null(f) || !file.exists(f)) return(NULL)
  mtime <- file.mtime(f)
  st <- .wdj_state$classification_cache
  if (!is.null(st) && identical(st$file, f) && identical(st$mtime, mtime)) {
    return(st$rows)
  }
  rows <- tryCatch(readRDS(f), error = function(e) NULL)
  cols <- names(countryatlas::country_classifications)
  if (!is.data.frame(rows) || !all(cols %in% names(rows))) {
    wdj_warn(c(
      "The cached World Bank classification at {.file {f}} cannot be read, so
       it is ignored.",
      "i" = "Run {.fn update_classifications} again, or
             {.code clear_country_cache(\"classifications\")} to remove it."
    ), class = "countryatlas_corrupt_cache", .frequency = "once",
    .frequency_id = "countryatlas-classification-cache")
    rows <- NULL
  }
  .wdj_state$classification_cache <- list(file = f, mtime = mtime, rows = rows)
  rows
}

# The bundled table plus the fetched rows, the fetched first: a lookup that
# matches both (a region the World Bank has since changed) takes the fetched
# one. `valid_through` moves to the last fetched fiscal year.
wb_classification_table <- function() {
  tab <- countryatlas::country_classifications
  extra <- cached_classifications()
  if (is.null(extra) || !nrow(extra)) return(tab)
  extra <- tibble::as_tibble(extra)[, names(tab)]
  out <- dplyr::bind_rows(extra, tab)
  inc <- out$to[out$scheme == "wb_income"]
  attr(out, "valid_through") <- max(inc, na.rm = TRUE) - 1L
  attr(out, "downloaded") <- attr(cached_classifications(), "downloaded")
  out
}

# Remove the fetched rows: clear_country_cache("classifications").
clear_classification_cache <- function() {
  f <- classification_cache_file()
  if (!is.null(f) && file.exists(f)) {
    unlink(f)
    d <- dirname(f)
    if (!length(list.files(d, all.files = TRUE, no.. = TRUE))) unlink(d, recursive = TRUE)
  }
  .wdj_state$classification_cache <- NULL
  invisible(TRUE)
}

# The last fiscal year the bundled table covers.
bundled_fiscal_year <- function() {
  tab <- countryatlas::country_classifications
  fiscal_year(max(tab$to[tab$scheme == "wb_income"], na.rm = TRUE) - 1L)
}

# How a source record names the fiscal years a lookup used: "FY2027", or
# "FY2026-FY2028 (World Bank API, downloaded 2027-07-03)" when some came from
# update_classifications().
classification_vintage <- function(fys) {
  fys <- sort(unique(fys[!is.na(fys)]))
  if (!length(fys)) return(NA_character_)
  out <- if (length(fys) == 1L) sprintf("FY%d", fys) else
    sprintf("FY%d-FY%d", min(fys), max(fys))
  if (max(fys) > bundled_fiscal_year()) {
    dl <- attr(cached_classifications(), "downloaded")
    out <- paste0(out, " (World Bank API",
                  if (!is.null(dl)) paste0(", downloaded ", dl), ")")
  }
  out
}

#' Fetch the current World Bank classification
#'
#' `r lifecycle::badge("experimental")`
#' The bundled [country_classifications] end with the last fiscal year a
#' release carried. The World Bank publishes each fiscal year's income
#' groups, regions and lending categories on 1 July; `update_classifications()`
#' reads them from the World Bank's API and keeps them in the package cache,
#' where [classify_countries()], [world_data()] and [country_data()] find
#' them. It never runs by itself.
#'
#' @section What it checks before writing:
#' Nothing is written unless the answer passes every check: one class per
#' economy, labels the package knows, at least 200 economies, and no more than
#' 15 changes of income group from the year before (FY2027 had six). A breach
#' is an error and writes nothing.
#'
#' The API can lag 1 July. If it still serves the classes of the last fiscal
#' year the package has, nothing is written and a message says so; run it
#' again later. Taiwan, China is in the bundled table but not in the API, so
#' past the bundled table its income stays `NA`, and the report names it.
#' The Channel Islands (`CHI`) are classified by the World Bank but have no
#' ISO 3166 code, so they are left out, as in the bundled table.
#'
#' `clear_country_cache("classifications")` removes the fetched rows.
#'
#' @return Invisibly, a tibble of the economies whose class changed, with
#'   `iso3c`, `scheme` (`"income"`, `"region"` or `"lending"`), `before` and
#'   `after`, and the attributes `fiscal_year` (the year written, `NA` when
#'   nothing was) and `downloaded`.
#' @seealso [classify_countries()], [country_classifications]
#' @export
#' @examples
#' \dontrun{
#' update_classifications()
#' classify_countries(data.frame(iso3c = "VNM", year = 2028), "income")
#' }
update_classifications <- function() {
  today <- wdj_today()
  have <- wb_classification_table()
  last_fy <- fiscal_year(attr(have, "valid_through") %||%
                           (max(have$to[have$scheme == "wb_income"]) - 1L))
  now_fy <- fiscal_year(today)
  none <- function(fy = NA_integer_) {
    out <- tibble::tibble(iso3c = character(), scheme = character(),
                          before = character(), after = character())
    attr(out, "fiscal_year") <- fy
    attr(out, "downloaded") <- format(today)
    invisible(out)
  }
  if (now_fy <= last_fy) {
    wdj_inform(c(
      "The classification the package has covers FY{last_fy}, the current
       fiscal year, so there is nothing to update.",
      "i" = "The World Bank publishes FY{last_fy + 1L}'s classes on 1 July
             {last_fy}."
    ), class = "countryatlas_classification_current")
    return(none())
  }
  f <- classification_cache_file()
  if (is.null(f)) {
    wdj_abort(c(
      "There is no cache to keep the classification in.",
      "i" = "{.code options(countryatlas.cache_dir)} is empty; point it at a
             directory."
    ))
  }
  res <- wdj_http_get(CLASSIFICATIONS_API, accept = "application/json")
  api <- parse_wb_economies(http_text(res))
  check_wb_economies(api)
  prev <- latest_classes(have, last_fy)
  changes <- classification_changes(prev, api)
  if (!nrow(changes)) {
    wdj_inform(c(
      "The World Bank API still serves FY{last_fy}'s classes, so nothing was
       written.",
      "i" = "The API may not have moved to FY{now_fy} yet; run
             {.fn update_classifications} again later."
    ), class = "countryatlas_classification_lag")
    return(none())
  }
  check_wb_economies(api, changes)
  rows <- fiscal_year_rows(api, prev, now_fy)
  old <- cached_classifications()
  # A second run in the same fiscal year replaces that year's rows; earlier
  # years' stay, newest first, so a lookup takes the latest region spell.
  if (!is.null(old)) {
    old <- old[old$from < as.Date(sprintf("%d-07-01", now_fy - 1L)), ,
               drop = FALSE]
    rows <- dplyr::bind_rows(rows, old)
  }
  attr(rows, "downloaded") <- format(today)
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  saveRDS(rows, f)
  .wdj_state$classification_cache <- NULL
  missing_api <- setdiff(prev$iso3c[prev$scheme == "income" & !is.na(prev$value)],
                         api$iso3c)
  inc <- changes[changes$scheme == "income", , drop = FALSE]
  moves <- sprintf("%s: %s to %s", inc$iso3c, dplyr::coalesce(inc$before, "none"),
                   dplyr::coalesce(inc$after, "none"))
  n_econ <- length(unique(api$iso3c))
  wdj_inform(c(
    "Kept FY{now_fy}'s World Bank classification for {n_econ} economies
     (downloaded {format(today)}), with {nrow(inc)} income group{?s} changed.",
    stats::setNames(utils::head(moves, 15), rep("*", min(15L, length(moves)))),
    if (length(missing_api)) c(
      "!" = "Not in the World Bank's list, so {.val {NA}} from FY{now_fy}:
             {.val {missing_api}}.")
  ), class = "countryatlas_classification_updated")
  out <- changes
  attr(out, "fiscal_year") <- now_fy
  attr(out, "downloaded") <- format(today)
  invisible(out)
}

# The World Bank's economy list as a tibble: one row per economy with an ISO
# code, its income group, region and lending category. Aggregates and the
# Channel Islands (a World Bank code, not an ISO one) are left out.
parse_wb_economies <- function(txt, call = rlang::caller_env()) {
  js <- tryCatch(jsonlite::fromJSON(txt, simplifyVector = FALSE),
                 error = function(e) NULL)
  rows <- if (is.list(js) && length(js) >= 2L) js[[2L]]
  if (!is.list(rows) || !length(rows)) {
    wdj_abort(c(
      "The World Bank API did not return its list of economies.",
      "i" = "Nothing was written; try again later."
    ), class = "countryatlas_classification_invalid", call = call)
  }
  field <- function(r, k) {
    v <- r[[k]]$value %||% NA_character_
    v <- trimws(as.character(v))
    if (!nzchar(v)) NA_character_ else v
  }
  out <- tibble::tibble(
    iso3c = vapply(rows, function(r) as.character(r$id %||% NA), ""),
    region = vapply(rows, field, "", k = "region"),
    income = vapply(rows, field, "", k = "incomeLevel"),
    lending = vapply(rows, field, "", k = "lendingType"))
  out <- out[!is.na(out$region) & out$region != "Aggregates", , drop = FALSE]
  out[out$iso3c %in% wdj_known_iso3c(), , drop = FALSE]
}

# Each economy's classes in fiscal year `fy`, from the table (bundled and
# fetched): income and lending from that year's rows, region from the spell
# open on its last day.
latest_classes <- function(tab, fy) {
  at <- as.Date(sprintf("%d-06-30", fy))
  iso <- sort(unique(tab$iso3c))
  pick <- function(scheme) {
    t <- tab[tab$scheme == scheme & (is.na(tab$from) | tab$from <= at) &
               (is.na(tab$to) | tab$to > at), , drop = FALSE]
    t <- t[!duplicated(t$iso3c), , drop = FALSE]
    tibble::tibble(iso3c = iso, scheme = names(CLASSIFICATION_SCHEMES)[
      match(scheme, CLASSIFICATION_SCHEMES)], value = t$value[match(iso, t$iso3c)])
  }
  dplyr::bind_rows(lapply(CLASSIFICATION_SCHEMES, pick))
}

# Where the API differs from the classes the package has. A lending category
# the API spells "Not classified" is the bundled table's absence of one.
classification_changes <- function(prev, api) {
  long <- dplyr::bind_rows(lapply(names(CLASSIFICATION_SCHEMES), function(s) {
    v <- api[[s]]
    if (identical(s, "lending")) v[v %in% "Not classified"] <- NA_character_
    tibble::tibble(iso3c = api$iso3c, scheme = s, after = v)
  }))
  both <- dplyr::left_join(long, dplyr::rename(prev, before = "value"),
                           by = c("iso3c", "scheme"), na_matches = "never",
                           relationship = "one-to-one")
  diff <- !(is.na(both$before) & is.na(both$after)) &
    (is.na(both$before) | is.na(both$after) | both$before != both$after)
  both[diff, c("iso3c", "scheme", "before", "after"), drop = FALSE]
}

# The checks a fetched classification has to pass before anything is kept.
check_wb_economies <- function(api, changes = NULL, call = rlang::caller_env()) {
  tab <- countryatlas::country_classifications
  known <- list(
    income = income_levels(),
    region = unique(tab$value[tab$scheme == "wb_region"]),
    lending = c(unique(tab$value[tab$scheme == "wb_lending"]), "Not classified"))
  problems <- c(
    if (anyDuplicated(api$iso3c)) {
      sprintf("%d economies are listed twice.", sum(duplicated(api$iso3c)))
    },
    if (nrow(api) < 200L) sprintf("Only %d economies were listed.", nrow(api)),
    unlist(lapply(names(known), function(s) {
      bad <- setdiff(stats::na.omit(api[[s]]), known[[s]])
      if (length(bad)) {
        sprintf("Unknown %s label%s: %s.", s, if (length(bad) > 1L) "s" else "",
                paste(dQuote(bad, FALSE), collapse = ", "))
      }
    })),
    if (!is.null(changes) && sum(changes$scheme == "income") > 15L) {
      sprintf("%d income groups changed in one year, more than the 15 a real
               year has room for (FY2027 had six).",
              sum(changes$scheme == "income"))
    })
  if (length(problems)) {
    wdj_abort(c(
      "The World Bank's classification did not pass the checks, so nothing
       was written:",
      stats::setNames(problems, rep("x", length(problems))),
      "i" = "A label the package does not know needs a newer countryatlas
             release."
    ), class = "countryatlas_classification_invalid", call = call)
  }
  invisible(TRUE)
}

# The rows for fiscal year `fy`: income and lending for the year, and a region
# spell from its first day wherever the region has changed.
fiscal_year_rows <- function(api, prev, fy) {
  from <- as.Date(sprintf("%d-07-01", fy - 1L))
  to <- as.Date(sprintf("%d-07-01", fy))
  src <- sprintf("World Bank API, FY%d", fy)
  inc <- api[!is.na(api$income), , drop = FALSE]
  lend <- api[!is.na(api$lending) & api$lending != "Not classified", , drop = FALSE]
  old_region <- prev$value[prev$scheme == "region"][
    match(api$iso3c, prev$iso3c[prev$scheme == "region"])]
  moved <- api[!is.na(api$region) & (is.na(old_region) | api$region != old_region),
               , drop = FALSE]
  tibble::tibble(
    iso3c = c(inc$iso3c, lend$iso3c, moved$iso3c),
    scheme = rep(c("wb_income", "wb_lending", "wb_region"),
                 c(nrow(inc), nrow(lend), nrow(moved))),
    value = c(inc$income, lend$lending, moved$region),
    from = from,
    to = c(rep(to, nrow(inc) + nrow(lend)), rep(as.Date(NA), nrow(moved))),
    source = src, note = NA_character_)
}
