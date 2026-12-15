# Shape contracts (test-shape-contracts.R).
#
# 4.0.0's per-verb argument checks passed for every new verb, and the bugs
# that 5.0.0 fixes were found by input *shapes* instead: a panel handed to a
# cross-section verb (aggregate_regions() added the years), tied values (the
# Markov classes shifted), a transformed column (its legend kept the old
# unit), key columns of different types (the year join died inside dplyr), a
# key repeated on one side (country_join() multiplied rows) and a non-finite
# value (an aggregate counted Inf as reporting). These helpers build each
# shape from one base frame, run a verb on it and reduce what happened to a
# signature that a contract can declare.

SHAPES <- c("panel", "ties", "transformed", "key_types", "dup", "nonfinite")

# One row per country with every value positive and present, so the base
# frame itself raises nothing.
shape_base <- function() {
  s <- countryatlas::world_snapshot$countries
  s <- s[stats::complete.cases(s[, c("gdp_per_capita", "population",
                                     "life_expectancy", "co2_per_capita")]), ]
  tibble::tibble(
    iso3c = s$iso3c, country = s$country, region = s$region, year = 2020L,
    v = s$gdp_per_capita, w = s$population, u = s$life_expectancy,
    num = round(s$population * s$co2_per_capita / 1000), den = s$population,
    a = s$co2_per_capita, b = s$life_expectancy / 10,
    c = log(s$gdp_per_capita))
}

shape_panel <- function(d) {
  early <- d
  early$year <- d$year - 1L
  early$v <- d$v * 0.97
  early$num <- round(d$num * 0.95)
  out <- rbind(early, d)
  out[order(out$iso3c, out$year), ]
}

shape_flows <- function() {
  tibble::tibble(from = c("France", "Germany", "Italy", "Spain", "Japan"),
                 to = c("Germany", "Italy", "Spain", "France", "Brazil"),
                 year = 2020L, w = c(10, 20, 30, 40, 50))
}

# The frame for one shape. `time` is the time shape the verb expects: for a
# cross-section verb the "panel" shape is a panel, for a panel verb it is a
# single year. `col` is the value column the shape varies.
shape_frame <- function(shape, time = c("cs", "panel", "flow"), col = "v") {
  time <- match.arg(time)
  if (identical(time, "flow")) {
    d <- shape_flows()
    col <- "w"
  } else {
    d <- shape_base()
    if (identical(time, "panel")) d <- shape_panel(d)
  }
  switch(shape,
    base = d,
    panel = if (identical(time, "cs")) shape_panel(d) else
      if (identical(time, "panel")) d[d$year == max(d$year), ] else {
        p <- d
        p$year <- p$year - 1L
        rbind(p, d)
      },
    ties = {
      x <- d[[col]]
      d[[col]] <- ifelse(x < stats::median(x), min(x), x)
      d
    },
    transformed = {
      source_info(d) <- data.frame(column = col, source = "Shape test",
                                   unit = "US$", label = "A shape value")
      d[[col]] <- d[[col]] / 1000
      d
    },
    key_types = {
      d$year <- as.character(d$year)
      d
    },
    dup = rbind(d, d[1L, ]),
    nonfinite = {
      d[[col]][1L] <- Inf
      d
    })
}

# What happened when `fn` met `d`, as a signature: "error:<class>" if it
# failed, otherwise the sorted classes of the warnings and of the package's
# classed messages, as "warning:<class>" and "message:<class>" joined by "+",
# or "ok" when there were none. A ggplot is built, so that a failure at draw
# time counts.
shape_signature <- function(fn, d) {
  seen <- character()
  res <- tryCatch(
    withCallingHandlers({
      out <- fn(d)
      if (inherits(out, "ggplot")) invisible(ggplot2::ggplot_build(out))
      out
    },
    warning = function(w) {
      seen <<- c(seen, paste0("warning:", class(w)[1L]))
      invokeRestart("muffleWarning")
    },
    message = function(m) {
      cl <- grep("^countryatlas_", class(m), value = TRUE)
      if (length(cl)) seen <<- c(seen, paste0("message:", cl[1L]))
      invokeRestart("muffleMessage")
    }),
    error = function(e) e)
  if (inherits(res, "error")) {
    cl <- class(res)
    cl <- cl[!cl %in% c("countryatlas_error", "rlang_error", "error",
                        "condition")]
    return(paste0("error:", if (length(cl)) cl[1L] else "countryatlas_error"))
  }
  seen <- sort(unique(seen))
  if (!length(seen)) "ok" else paste(seen, collapse = "+")
}
