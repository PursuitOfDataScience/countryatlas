# When each provider last updated what the package reads, for the weekly job
# summary (B2 of the 5.0.0 plan). A date that stops moving, or a request that
# fails, is how a retirement is noticed: the World Bank's v2 API has no
# deprecation notice, and WHO's OData API was announced for retirement.
pkgload::load_all(".", quiet = TRUE)
row <- function(provider, what) {
  val <- tryCatch(what(), error = function(e) paste("FAILED:", conditionMessage(e)))
  cat(sprintf("| %s | %s |\n", provider, val))
  invisible(val)
}
cat("### Provider updates\n\n| Provider | Last updated |\n| :- | :- |\n")
wb <- row("World Bank WDI (source 2)", function() {
  js <- jsonlite::fromJSON(http_text(wdj_http_get(
    "https://api.worldbank.org/v2/sources/2?format=json")))
  js[[2]]$lastupdated
})
row("World Bank WDI archive, newest release", function() {
  v <- wdi_vintages()
  as.character(max(v$vintage))
})
row("World Bank economy list (economies)", function() {
  nrow(parse_wb_economies(http_text(wdj_http_get(CLASSIFICATIONS_API))))
})
if (startsWith(wb, "FAILED")) quit(status = 1)
