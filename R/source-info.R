# Source metadata that travels with the data -----------------------------------------
#
# A fetched column used to arrive as a bare number. Nothing in the frame said
# which provider it came from, in what unit, from which release or when it was
# fetched, so a map drawn from it could say none of that either, and two
# series in different units could be "compared" without a word. Every fetch
# now attaches a table describing its value columns, the verbs that reshape a
# frame carry it along, and the map verbs copy it into their provenance.

SOURCE_INFO_COLS <- c("column", "source", "indicator", "label", "unit",
                      "provider_updated", "fetched_at", "vintage", "licence",
                      "citation")

# One row per value column. Every field is character, NA where unknown.
source_info_rows <- function(column, source = NA, indicator = NA, label = NA,
                             unit = NA, provider_updated = NA, fetched_at = NA,
                             vintage = NA, licence = NA, citation = NA) {
  n <- length(column)
  f <- function(x) {
    x <- as.character(x)
    if (!length(x)) x <- NA_character_
    rep_len(x, n)
  }
  tibble::tibble(column = as.character(column), source = f(source),
                 indicator = f(indicator), label = f(label), unit = f(unit),
                 provider_updated = f(provider_updated),
                 fetched_at = f(fetched_at), vintage = f(vintage),
                 licence = f(licence), citation = f(citation))
}

empty_source_info <- function() source_info_rows(character())

# Attach `info` to `x`, keeping only the rows that describe a column `x` has
# and the last row for any column described twice. The columns in `fresh` get
# a new copy of their values (see snapshot_source_values()): a fetch writing
# its record, or source_info<- describing a column. The others keep the copy
# they already had, so a record carried through a verb keeps describing the
# values it was written for.
set_source_info <- function(x, info, fresh = info$column, values = NULL) {
  if (is.null(info) || !nrow(info)) {
    attr(x, "countryatlas_sources") <- NULL
    attr(x, SOURCE_VALUES_ATTR) <- NULL
    return(x)
  }
  info <- info[info$column %in% names(x), , drop = FALSE]
  info <- info[!duplicated(info$column, fromLast = TRUE), , drop = FALSE]
  info$modified <- NULL
  attr(x, "countryatlas_sources") <- if (nrow(info)) info else NULL
  old <- values %||% attr(x, SOURCE_VALUES_ATTR) %||% list()
  keep <- old[intersect(names(old), setdiff(info$column, fresh))]
  new <- snapshot_source_values(x, intersect(fresh, info$column))
  vals <- c(keep, new)
  attr(x, SOURCE_VALUES_ATTR) <- if (length(vals)) vals else NULL
  x
}

# Combine the descriptions carried by several frames onto `x`, with the values
# each record was written for.
carry_source_info <- function(x, ...) {
  frames <- list(...)
  infos <- lapply(frames, function(f) attr(f, "countryatlas_sources"))
  keep <- !vapply(infos, is.null, NA)
  if (!any(keep)) return(x)
  vals <- list()
  for (f in frames[keep]) {
    v <- attr(f, SOURCE_VALUES_ATTR)
    if (length(v)) vals[names(v)] <- v
  }
  set_source_info(x, dplyr::bind_rows(infos[keep]), fresh = character(),
                  values = vals)
}

# The values each described column held when its record was written, keyed
# by iso3c (and year, on a panel). 4.0.0 keyed records by column name alone,
# and dplyr's mutate() keeps attributes, so gdp_per_capita / 1000 kept its
# "constant 2015 US$" legend over values a thousand times smaller, and a
# column overwritten with life expectancy was cited as GDP. With the values
# kept, every reader can ask whether the record still describes the column.
# Rows with no code are not kept: there is nothing to find them by later.
SOURCE_VALUES_ATTR <- "countryatlas_source_values"

snapshot_source_values <- function(x, cols) {
  df <- sf_drop(x)
  if (!length(cols) || !"iso3c" %in% names(df)) return(list())
  iso <- as.character(df$iso3c)
  yr <- if ("year" %in% names(df)) as.character(df$year)
  key <- if (is.null(yr)) iso else paste(iso, yr, sep = "\r")
  ok <- !blank_key(iso) & !duplicated(key)
  base <- list(iso3c = iso[ok], year = if (!is.null(yr)) yr[ok])
  out <- lapply(cols, function(cl) c(base, list(value = df[[cl]][ok])))
  stats::setNames(out, cols)
}

# Whether `col` of `x` no longer holds the values its record was written for:
# TRUE when a value present in both differs, or a value is present where the
# record had none (an imputation is not the provider's figure); FALSE when the
# values it shares with the record agree; NA when there is nothing to compare
# (no copy, no codes, or no keys in common). Rows removed by filter() or added
# by a join do not count, and a value set to missing is a value dropped, not
# changed. Without a year on both sides, a value counts as unchanged when it is
# one of the values recorded for its country.
source_column_modified <- function(x, col, snap) {
  if (is.null(snap) || !col %in% names(x)) return(NA)
  df <- sf_drop(x)
  if (!"iso3c" %in% names(df)) return(NA)
  iso <- as.character(df$iso3c)
  cur <- df[[col]]
  old <- snap$value
  if (is.factor(cur)) cur <- as.character(cur)
  if (is.factor(old)) old <- as.character(old)
  has <- function(v) if (is.numeric(v)) is.finite(v) else !is.na(v)
  if (!is.null(snap$year) && "year" %in% names(df)) {
    m <- match(paste(iso, as.character(df$year), sep = "\r"),
               paste(snap$iso3c, snap$year, sep = "\r"))
    ok <- !is.na(m) & !blank_key(iso)
    if (!any(ok)) return(NA)
    a <- cur[ok]
    b <- old[m[ok]]
    added <- has(a) & !has(b)
    both <- has(a) & has(b)
    return(any(added) || !all(values_agree(a[both], b[both])))
  }
  ok <- !blank_key(iso) & iso %in% snap$iso3c
  if (!any(ok)) return(NA)
  a <- cur[ok]
  live <- has(a)
  if (!any(live)) return(FALSE)
  rec <- has(old)
  pair <- function(i, v) paste(i, value_token(v), sep = "\r")
  !all(pair(iso[ok][live], a[live]) %in% pair(snap$iso3c[rec], old[rec]))
}

# Equal values, numbers to within rounding error. A change of type (numbers
# formatted as text) is a change.
values_agree <- function(a, b) {
  if (!length(a)) return(logical())
  if (is.numeric(a) && is.numeric(b)) {
    eq <- a == b
    fin <- is.finite(a) & is.finite(b)
    eq[fin] <- abs(a[fin] - b[fin]) <= 1e-9 * pmax(abs(a[fin]), abs(b[fin]))
    return(eq %in% TRUE)
  }
  if (is.numeric(a) != is.numeric(b)) return(rep(FALSE, length(a)))
  as.character(a) == as.character(b)
}

# A value as text for a set comparison: numbers to 12 significant digits, so
# a value read back from a computation still matches its record.
value_token <- function(v) {
  if (is.numeric(v)) formatC(v, digits = 12, format = "g") else as.character(v)
}

# The record for the columns of `x`, each with `modified` from the values it
# was written for. A record whose column is gone (renamed or dropped) is left
# out: it describes nothing in `x`.
checked_source_info <- function(x, cols = NULL) {
  info <- attr(x, "countryatlas_sources")
  if (is.null(info)) return(NULL)
  info <- info[info$column %in% names(x), , drop = FALSE]
  if (!is.null(cols)) info <- info[info$column %in% cols, , drop = FALSE]
  if (!nrow(info)) return(NULL)
  vals <- attr(x, SOURCE_VALUES_ATTR) %||% list()
  info$modified <- vapply(info$column, function(cl) {
    source_column_modified(x, cl, vals[[cl]])
  }, NA, USE.NAMES = FALSE)
  info
}

# Say once a session, per column, that its record describes values the column
# no longer holds, as the maps fall back to the column name for it.
inform_source_modified <- function(info) {
  if (is.null(info)) return(invisible(NULL))
  for (cl in info$column[info$modified %in% TRUE]) {
    wdj_inform(c(
      "{.field {cl}} has changed since it was downloaded, so its source record
       no longer describes it: the legend shows the column name and the
       caption says {.val modified}.",
      "i" = "Give a derived column its own record with {.code source_info<-}."
    ), class = "countryatlas_source_modified", .frequency = "once",
    .frequency_id = paste0("countryatlas-source-modified-", cl))
  }
  invisible(NULL)
}

#' Where the numbers came from
#'
#' `r lifecycle::badge("stable")`
#' Every fetch -- [fetch_indicator()], [country_data()], [world_data()],
#' [add_indicator()], and the population, deflator and PPP series that
#' [per_capita()], [deflate()] and [to_ppp()] fetch for themselves -- records
#' which provider each value column came from, in what unit, from which
#' release and when. `source_info()` reads that record; `source_info<-` writes
#' one for your own data, so a map of it can say where it came from too.
#'
#' @param x A data frame.
#' @param value A data frame with a `column` column naming columns of `x`, and
#'   any of `source`, `indicator`, `label`, `unit`, `provider_updated`,
#'   `fetched_at`, `vintage`, `licence` and `citation`; or `NULL` to remove the
#'   record.
#'
#' @return `source_info()`: a tibble, one row per described column of `x`,
#'   with the ten fields above and `modified` (see below; no rows when nothing
#'   is recorded). `source_info<-`: `x` with the record attached.
#'
#' @section Which verbs keep it:
#' The record is an attribute. dplyr's `filter()`, `mutate()`, `arrange()`,
#' `select()` and `left_join()` (on the left-hand side) keep a data frame's
#' attributes, and `summarise()` drops them; the package's own verbs carry the
#' record explicitly, including [attach_geometry()], which builds its result
#' from the geometry. The map verbs copy it into [map_provenance()], whose
#' print method names the source of the fill, and `footnote = "auto"` adds a
#' one-line source note to the caption.
#'
#' @section A record checks its column:
#' Because `mutate()` keeps the record, `mutate(gdp = gdp / 1000)` would
#' otherwise keep a legend in the old unit. So a record keeps the values its
#' column held when it was written, keyed by `iso3c` and `year`, and every
#' reader compares them with the column on the keys both share: rows removed
#' by `filter()` or added by a join do not matter, a changed value does, and
#' so does a value filled in where the record had none. `modified` is `TRUE`
#' for a column that has changed, `FALSE` for one that has not, and `NA` when
#' there is nothing to compare (no `iso3c`, or a record written before
#' 5.0.0). A changed column keeps its record, reported as derived: the legend
#' shows the column name, the caption says "(modified)",
#' [map_citation()] cites the origin with "values transformed after download",
#' and a message names the column once a session (class
#' `countryatlas_source_modified`). A record whose column was renamed or
#' dropped describes nothing and is left out. To describe a derived column,
#' give it its own record with `source_info<-`, which keeps the values as they
#' are then.
#'
#' @seealso [map_provenance()], [compare_sources()], [compare_vintages()]
#' @export
#' @examples
#' d <- data.frame(iso3c = c("FRA", "DEU"), rate = c(7.3, 3.1))
#' source_info(d) <- data.frame(column = "rate", source = "My survey",
#'                              unit = "%", fetched_at = "2026-10-01")
#' source_info(d)
source_info <- function(x) {
  info <- checked_source_info(x)
  if (is.null(info)) {
    out <- empty_source_info()
    out$modified <- logical()
    return(out)
  }
  info
}

#' @rdname source_info
#' @export
`source_info<-` <- function(x, value) {
  # The default header would deparse the whole of `value`.
  if (!is.data.frame(x)) {
    wdj_abort(c("{.arg x} must be a data frame.",
                "x" = "Got {.obj_type_friendly {x}}."),
              call = quote(source_info(x) <- value))
  }
  if (is.null(value)) {
    attr(x, "countryatlas_sources") <- NULL
    return(x)
  }
  if (!is.data.frame(value) || !"column" %in% names(value)) {
    wdj_abort(c(
      "{.arg value} must be a data frame with a {.field column} column.",
      "i" = "One row per described column; see {.help countryatlas::source_info}."
    ), call = quote(source_info(x) <- value))
  }
  # `modified` is what source_info() reports, not something to write, so a
  # record read from one frame can be written onto another.
  value$modified <- NULL
  extra <- setdiff(names(value), SOURCE_INFO_COLS)
  if (length(extra)) {
    wdj_abort(c(
      "{.arg value} has {cli::qty(length(extra))}{?a field/fields} the record
       does not hold: {.field {extra}}.",
      "i" = "The fields are {.field {SOURCE_INFO_COLS}}."
    ), call = quote(source_info(x) <- value))
  }
  miss <- setdiff(as.character(value$column), names(x))
  if (length(miss)) {
    wdj_abort(c(
      "{.arg value} describes {cli::qty(length(miss))}{?a column/columns}
       {.arg x} does not have: {.field {miss}}."
    ), call = quote(source_info(x) <- value))
  }
  args <- lapply(as.list(value), as.character)
  info <- do.call(source_info_rows, args)
  set_source_info(x, carry_existing(x, info), fresh = info$column)
}

# Keep what was already recorded for the columns `info` does not describe.
carry_existing <- function(x, info) {
  old <- attr(x, "countryatlas_sources")
  if (is.null(old)) return(info)
  dplyr::bind_rows(old[!old$column %in% info$column, , drop = FALSE], info)
}

# How a source is named in a caption and a provenance print.
source_display <- function(source) {
  known <- c(wdi = "World Bank WDI", owid = "Our World in Data", oecd = "OECD",
             imf = "IMF", ilo = "ILO", eurostat = "Eurostat",
             comtrade = "UN Comtrade")
  out <- unname(known[source])
  out[is.na(out)] <- source[is.na(out)]
  out
}

# "World Bank WDI NY.GDP.PCAP.KD (constant 2015 US$), release 2026-07,
# fetched 2026-10-01": one line per described column, for map_provenance().
source_line <- function(row) {
  bits <- paste(stats::na.omit(c(source_display(row$source), row$indicator)),
                collapse = " ")
  if (!is.na(row$unit)) bits <- paste0(bits, " (", row$unit, ")")
  extra <- c(if (!is.na(row$vintage)) paste("release", row$vintage),
             if (!is.na(row$fetched_at)) paste("fetched", row$fetched_at),
             if (isTRUE(row$modified)) "values transformed after download")
  paste(c(bits, extra), collapse = ", ")
}

# The caption's short form: "Source: World Bank WDI, release 2026-07."
source_caption <- function(info) {
  if (is.null(info) || !nrow(info)) return(NULL)
  who <- unique(vapply(seq_len(nrow(info)), function(i) {
    r <- info[i, ]
    src <- source_display(r$source)
    if (isTRUE(r$modified)) src <- paste(src, "(modified)")
    paste(c(src, if (!is.na(r$vintage)) paste("release", r$vintage)),
          collapse = ", ")
  }, character(1)))
  who <- who[!is.na(who) & nzchar(who)]
  if (!length(who)) return(NULL)
  paste0("Source: ", paste(who, collapse = "; "), ".")
}

# A legend title from the fill's source record: its label, with the unit when
# the label does not already carry it, wrapped to fit a legend; the column
# name when there is no record. "GDP per capita (constant 2015 US$)" says what
# the colours measure where "gdp_per_capita" only names a column.
legend_title <- function(data, fill_name) {
  info <- fill_source_info(data, fill_name)
  if (is.null(info) || !nrow(info)) return(fill_name)
  # A changed column is no longer what the label and unit describe.
  if (isTRUE(info$modified[1])) return(fill_name)
  lab <- info$label[1]
  unit <- info$unit[1]
  if (is.na(lab) || !nzchar(trimws(lab))) return(fill_name)
  if (!is.na(unit) && nzchar(trimws(unit)) && !grepl(unit, lab, fixed = TRUE)) {
    lab <- sprintf("%s (%s)", lab, unit)
  }
  paste(strwrap(lab, width = 24), collapse = "\n")
}
