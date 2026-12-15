# The economies the World Bank's WDI covers, for the coverage line (V1 of the
# 5.0.0 plan): a map of WDI data counts against these rather than against
# every territory the basemap draws, and names the rest as outside World Bank
# coverage. It is not country_classifications' list, which holds Taiwan,
# China (absent from WDI) and lacks the Channel Islands (`CHI`, a World Bank
# code with no ISO 3166 code and no polygon, so it is left out here too).
#
# Run from the package root:  Rscript data-raw/wdi_economies.R
pkgload::load_all(".", quiet = TRUE)
api <- parse_wb_economies(http_text(wdj_http_get(CLASSIFICATIONS_API,
                                                 accept = "application/json")))
wdi_economies <- sort(unique(api$iso3c))
attr(wdi_economies, "as_of") <- format(Sys.Date())
stopifnot(length(wdi_economies) >= 200L, !"TWN" %in% wdi_economies,
          !"CHI" %in% wdi_economies)
sys <- new.env()
if (file.exists("R/sysdata.rda")) load("R/sysdata.rda", envir = sys)
assign("wdi_economies", wdi_economies, envir = sys)
save(list = ls(sys), envir = sys, file = "R/sysdata.rda", compress = "xz")
message(sprintf("wdi_economies: %d economies, as of %s", length(wdi_economies),
                attr(wdi_economies, "as_of")))
