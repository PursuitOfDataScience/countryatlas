# Fail when the World Bank's current income classification differs from the
# latest fiscal year in the bundled country_classifications (R3 of the 5.0.0
# plan). The classes change on 1 July; from then until a release carries the
# new fiscal year, this step is red, so CI says a refresh is due before a user
# meets an NA. The differences go to the job summary.
pkgload::load_all(".", quiet = TRUE)
res <- wdj_http_get(CLASSIFICATIONS_API, accept = "application/json")
api <- parse_wb_economies(http_text(res))
tab <- countryatlas::country_classifications
last_fy <- fiscal_year(attr(tab, "valid_through"))
ch <- classification_changes(latest_classes(tab, last_fy), api)
ch <- ch[ch$scheme == "income", , drop = FALSE]
out <- Sys.getenv("GITHUB_STEP_SUMMARY")
say <- function(...) {
  txt <- paste0(...)
  cat(txt, "\n")
  if (nzchar(out)) cat(txt, "\n", file = out, append = TRUE)
}
say("### World Bank classification against the bundled FY", last_fy)
say(nrow(api), " economies in the API; ", nrow(ch), " income groups differ.")
if (nrow(ch)) {
  say(paste0("- ", ch$iso3c, ": ", ch$before, " -> ", ch$after, collapse = "\n"))
  say("The classification has moved: run the annual refresh ",
      "(data-raw/ANNUAL-REFRESH.md).")
  quit(status = 1)
}
