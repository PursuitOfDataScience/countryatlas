# Run every example on every help page, \dontrun{} and \donttest{} included,
# each in its own environment, and fail at the end naming every page whose
# examples errored. R CMD check never runs \dontrun{}, and three of those
# examples were broken by 4.0.0's own interface changes (an Our World in Data
# name that is not a chart slug, a World Bank release without the series)
# with every check green. Needs the network; run from the weekly live job.
pkgload::load_all(".", quiet = TRUE)
grDevices::pdf(NULL)
rd <- list.files("man", pattern = "[.]Rd$", full.names = TRUE)
failed <- character()
for (f in rd) {
  code <- tempfile(fileext = ".R")
  tools::Rd2ex(f, code, commentDontrun = FALSE, commentDonttest = FALSE)
  if (!file.exists(code)) next
  env <- new.env(parent = globalenv())
  t0 <- proc.time()[["elapsed"]]
  err <- tryCatch({
    source(code, local = env, echo = FALSE)
    NULL
  }, error = function(e) conditionMessage(e))
  took <- proc.time()[["elapsed"]] - t0
  page <- basename(f)
  if (is.null(err)) {
    cat(sprintf("ok    %-36s %6.1f s\n", page, took))
  } else {
    cat(sprintf("ERROR %-36s %6.1f s  %s\n", page, took,
                substr(gsub("\\s+", " ", err), 1, 200)))
    failed <- c(failed, page)
  }
}
if (length(failed)) {
  stop(length(failed), " help page(s) with failing examples: ",
       paste(failed, collapse = ", "), call. = FALSE)
}
