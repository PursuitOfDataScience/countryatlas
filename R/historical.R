# Historical / dissolved entities ------------------------------------------------

# Alias -> canonical historical-entity name, shared by dissolve_country() and
# check_country_match(). Lowercased, whitespace-squished exact matches; kept
# deliberately small and unambiguous ("Sudan" alone is NOT here -- it is a
# current country -- only the explicitly historical spellings are).
historical_aliases <- function() {
  c(
    "ussr"                                    = "Soviet Union",
    "u.s.s.r."                                = "Soviet Union",
    "soviet union"                            = "Soviet Union",
    "the soviet union"                        = "Soviet Union",
    "union of soviet socialist republics"     = "Soviet Union",
    "yugoslavia"                              = "Yugoslavia",
    "sfr yugoslavia"                          = "Yugoslavia",
    "sfry"                                    = "Yugoslavia",
    "socialist federal republic of yugoslavia" = "Yugoslavia",
    "serbia and montenegro"                   = "Serbia and Montenegro",
    "fr yugoslavia"                           = "Serbia and Montenegro",
    "federal republic of yugoslavia"          = "Serbia and Montenegro",
    "czechoslovakia"                          = "Czechoslovakia",
    "czecho-slovakia"                         = "Czechoslovakia",
    "east germany"                            = "East Germany",
    "german democratic republic"              = "East Germany",
    "gdr"                                     = "East Germany",
    "netherlands antilles"                    = "Netherlands Antilles",
    "north yemen"                             = "North Yemen",
    "yemen arab republic"                     = "North Yemen",
    "south yemen"                             = "South Yemen",
    "people's democratic republic of yemen"   = "South Yemen",
    "democratic yemen"                        = "South Yemen",
    "sudan (former)"                          = "Sudan (former)",
    "sudan (pre-2011)"                        = "Sudan (former)",
    "former sudan"                            = "Sudan (former)",
    "united arab republic"                    = "United Arab Republic",
    "tanganyika"                              = "Tanganyika",
    "zanzibar"                                = "Zanzibar",
    "north vietnam"                           = "North Vietnam",
    "democratic republic of vietnam"          = "North Vietnam",
    "south vietnam"                           = "South Vietnam",
    "republic of vietnam"                     = "South Vietnam"
  )
}

# Normalise free-text names for alias lookup.
#
# [\h\v], the package's Unicode whitespace class (see wdj_to_iso3c()), not
# trimws()'s ASCII default or TRE's \s: a non-breaking space from a web paste
# survived both, the alias missed, and "USSR<nbsp>" fell through to
# countrycode, which resolves it to Russia alone -- the silent mis-resolution
# dissolve_country() and check_country_match() exist to catch.
normalize_historical <- function(x) {
  x <- trimws(as.character(x), whitespace = "[\\h\\v]")
  ascii_lower(gsub("[\\h\\v]+", " ", x, perl = TRUE))
}

#' Resolve dissolved entities to their successor states
#'
#' `r lifecycle::badge("stable")`
#' Historical data is full of countries that no longer exist -- the USSR,
#' Yugoslavia, Czechoslovakia -- and they poison naive joins twice over: most
#' are silently unmatched, and some are silently *mis*matched
#' (`countrycode` resolves `"USSR"` to Russia alone, so Soviet-era totals
#' quietly become Russian totals). `dissolve_country()` resolves a mixed
#' vector of historical and modern names against the curated
#' [historical_codes] crosswalk: dissolved entities expand to one row per
#' successor state (one-to-many, dated), while modern names pass through as
#' single rows -- so a whole messy column can be piped in unchanged.
#'
#' @param x A character vector of country names (historical and/or modern).
#' @param warn Whether to warn about names that match neither a historical
#'   entity nor a modern country (default `TRUE`).
#'
#' @return A tibble with one row per (input, successor) pair: `input` (as
#'   given), `historical` (canonical dissolved-entity name, `NA` for modern
#'   countries), `dissolved` (year the entity ceased to exist, `NA` for
#'   modern), `iso3c` and `country` (the successor state). Unmatched inputs
#'   yield one row with `iso3c = NA`.
#' @export
#' @seealso [historical_codes] for the crosswalk itself and the successor
#'   policy (e.g. Kosovo's inclusion in the Yugoslavia list);
#'   [check_country_match()], whose `historical` column flags these entities;
#'   [repair_country_names()], which deliberately leaves them alone.
#' @examples
#' dissolve_country(c("USSR", "Czechoslovakia", "France"))
#' # One-to-many: Yugoslavia expands to its successor territories
#' dissolve_country("Yugoslavia")
dissolve_country <- function(x, warn = TRUE) {
  check_bool(warn, "warn")
  # Before as.character(), which deparses a data frame column-wise: a frame
  # came back as the "countries" `c("USA", "FRA")` and `c(1, 2)`.
  check_country_vector(x)
  x <- as.character(x)
  empty <- tibble::tibble(input = character(), historical = character(),
                          dissolved = integer(), iso3c = character(),
                          country = character())
  if (!length(x)) return(empty)
  aliases <- historical_aliases()
  canon <- unname(aliases[normalize_historical(x)])

  out <- lapply(seq_along(x), function(i) {
    if (!is.na(canon[i])) {
      rows <- countryatlas::historical_codes[
        countryatlas::historical_codes$historical == canon[i], ]
      return(tibble::tibble(
        input = x[i],
        historical = rows$historical,
        dissolved = rows$dissolved,
        iso3c = rows$iso3c,
        country = rows$country
      ))
    }
    iso <- wdj_to_iso3c(x[i])
    tibble::tibble(
      input = x[i],
      historical = NA_character_,
      dissolved = NA_integer_,
      iso3c = iso,
      country = convert_country(iso, to = "country", origin = "iso3c", warn = FALSE)
    )
  })
  out <- dplyr::bind_rows(out)

  if (isTRUE(warn)) {
    # A missing input is not a name that failed to match: it came back as
    # `NA` in the "matched neither" list, as country_timeline() did, while
    # standardize_country() and convert_country() leave it unreported.
    miss <- unique(out$input[is.na(out$iso3c) & !is.na(out$input)])
    if (length(miss)) {
      wdj_warn(c(
        "{length(miss)} name{?s} matched neither a historical entity nor a modern country:",
        "*" = "{.val {miss}}",
        "i" = "See {.fn check_country_match} for close-name suggestions."
      ))
    }
  }
  out
}
