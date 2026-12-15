# update_classifications() (R2) and the clock tests (T2): the dated
# classification read with the clock moved past the end of the bundled table.

# The recorded economy list, with some economies' classes changed: what the
# API would serve after 1 July.
wb_countries_text <- function(income = NULL, region = NULL, drop = NULL,
                              lending = NULL) {
  js <- jsonlite::fromJSON(fixture_path("wb-countries.json"),
                           simplifyVector = FALSE)
  for (iso in names(income)) {
    for (i in seq_along(js[[2]])) {
      if (identical(js[[2]][[i]]$id, iso)) js[[2]][[i]]$incomeLevel$value <- income[[iso]]
    }
  }
  for (iso in names(region)) {
    for (i in seq_along(js[[2]])) {
      if (identical(js[[2]][[i]]$id, iso)) js[[2]][[i]]$region$value <- region[[iso]]
    }
  }
  for (iso in names(lending)) {
    for (i in seq_along(js[[2]])) {
      if (identical(js[[2]][[i]]$id, iso)) js[[2]][[i]]$lendingType$value <- lending[[iso]]
    }
  }
  if (length(drop)) {
    js[[2]] <- Filter(function(r) !r$id %in% drop, js[[2]])
  }
  as.character(jsonlite::toJSON(js, auto_unbox = TRUE, null = "null"))
}

local_classification_env <- function(today, text = NULL, .env = parent.frame()) {
  withr::local_options(countryatlas.cache_dir = withr::local_tempdir(.local_envir = .env),
                       .local_envir = .env)
  testthat::local_mocked_bindings(wdj_today = function() as.Date(today),
                                  .package = "countryatlas", .env = .env)
  rlang::local_options(rlib_warning_verbosity = "verbose",
                       rlib_message_verbosity = "verbose", .frame = .env)
  local_fixture_http(list(
    "api.worldbank.org/v2/country?format=json" = function(url) {
      fixture_response(text = text %||% wb_countries_text(), url = url)
    }), .env = .env)
}

test_that("the clock moved past FY2027 makes every lookup say so", {
  skip_slow_on_cran()
  local_classification_env("2027-07-01")
  # classification_now() keeps FY2027's last day, and says the classes may
  # be out of date.
  expect_warning(now <- countryatlas:::classification_now(),
                 class = "countryatlas_beyond_table")
  expect_identical(now, as.Date("2027-06-30"))
  # A frame without a year takes FY2027's classes, with the same warning.
  expect_warning(cl <- classify_countries(data.frame(iso3c = "VNM"), "income"),
                 class = "countryatlas_beyond_table")
  expect_identical(as.character(cl$income), "Upper middle income")
  expect_identical(source_info(cl)$vintage, "FY2027")
  # A dated row past the table is NA, and the warning names the remedy.
  w <- tryCatch(classify_countries(data.frame(iso3c = "VNM", year = 2028),
                                   "income"), warning = identity)
  expect_s3_class(w, "countryatlas_beyond_table")
  expect_match(cli::ansi_strip(conditionMessage(w)), "update_classifications()",
               fixed = TRUE)
  out <- suppressWarnings(classify_countries(
    data.frame(iso3c = c("VNM", "PAK"), year = 2028), c("income", "region")))
  expect_true(all(is.na(out$income)))
  expect_false(anyNA(out$region))
  # world_data()'s classes come from the same table, through the same clock.
  expect_warning(wd <- countryatlas:::country_classification("VNM", "income"),
                 class = "countryatlas_beyond_table")
  expect_identical(as.character(wd$income), "Upper middle income")
})

test_that("a clock in 2028 still answers 2027 and says 2028 is beyond", {
  local_classification_env("2028-01-01")
  expect_warning(countryatlas:::classification_now(),
                 class = "countryatlas_beyond_table")
  cl <- suppressWarnings(classify_countries(
    data.frame(iso3c = "VNM", year = c(2027, 2028)), "income"))
  expect_identical(as.character(cl$income), c("Upper middle income", NA))
  # The bundled table says how far it goes.
  expect_identical(attr(countryatlas::country_classifications, "valid_through"),
                   as.Date("2027-06-30"))
})

test_that("update_classifications() does nothing while the table is current", {
  seen <- local_classification_env("2026-12-14")
  expect_message(res <- update_classifications(),
                 class = "countryatlas_classification_current")
  expect_identical(nrow(res), 0L)
  expect_true(is.na(attr(res, "fiscal_year")))
  # No request was made, and nothing was written.
  expect_identical(seen$urls, character())
  expect_false(file.exists(countryatlas:::classification_cache_file()))
})

test_that("update_classifications() keeps a new fiscal year after 1 July", {
  skip_slow_on_cran()
  txt <- wb_countries_text(
    income = c(VNM = "High income", PAK = "Upper middle income",
               ETH = "Lower middle income"),
    region = c(AFG = "South Asia"))
  seen <- local_classification_env("2027-07-03", txt)
  expect_message(res <- update_classifications(),
                 class = "countryatlas_classification_updated")
  expect_length(seen$urls, 1L)
  expect_identical(attr(res, "fiscal_year"), 2028L)
  expect_identical(attr(res, "downloaded"), "2027-07-03")
  inc <- res[res$scheme == "income", ]
  expect_setequal(inc$iso3c, c("VNM", "PAK", "ETH"))
  expect_identical(inc$after[inc$iso3c == "VNM"], "High income")
  expect_true(file.exists(countryatlas:::classification_cache_file()))
  # A 2028 row now classifies, silently, from the fetched year.
  expect_silent(cl <- classify_countries(
    data.frame(iso3c = c("VNM", "FRA", "AFG", "AFG"), year = c(2028, 2028, 2028, 2026)),
    c("income", "region")))
  expect_identical(as.character(cl$income),
                   c("High income", "High income", "Low income", "Low income"))
  # The region move holds from 1 July 2027; the year before keeps the old one.
  expect_identical(cl$region[3], "South Asia")
  expect_identical(cl$region[4],
                   "Middle East, North Africa, Afghanistan & Pakistan")
  si <- source_info(cl)
  expect_match(si$vintage[si$column == "income"],
               "FY2026-FY2028 (World Bank API, downloaded 2027-07-03)", fixed = TRUE)
  # "Now" is FY2028, without a warning.
  expect_silent(now <- countryatlas:::classification_now())
  expect_identical(now, as.Date("2027-07-03"))
  # Taiwan, China is not in the API: past FY2027 its income is NA.
  tw <- classify_countries(data.frame(iso3c = "TWN", year = c(2027, 2028)), "income")
  expect_identical(as.character(tw$income), c("High income", NA))
  # A second run the same year replaces the year rather than adding to it.
  suppressMessages(update_classifications())
  rows <- readRDS(countryatlas:::classification_cache_file())
  expect_false(anyDuplicated(rows[, c("iso3c", "scheme", "from")]) > 0)
  # clear_country_cache() removes the fetched rows, and 2028 is NA again.
  clear_country_cache("classifications")
  expect_false(file.exists(countryatlas:::classification_cache_file()))
  expect_warning(classify_countries(data.frame(iso3c = "VNM", year = 2028), "income"),
                 class = "countryatlas_beyond_table")
})

test_that("update_classifications() writes nothing while the API lags", {
  skip_slow_on_cran()
  local_classification_env("2027-07-02", wb_countries_text())
  expect_message(res <- update_classifications(),
                 class = "countryatlas_classification_lag")
  expect_identical(nrow(res), 0L)
  expect_false(file.exists(countryatlas:::classification_cache_file()))
})

test_that("update_classifications() refuses an answer that fails its checks", {
  skip_slow_on_cran()
  iso16 <- c("AFG", "AGO", "ALB", "ARG", "ARM", "AZE", "BDI", "BEN", "BFA",
             "BGD", "BOL", "BRA", "CAF", "CHN", "CIV", "CMR")
  bad <- list(
    too_many = wb_countries_text(income = stats::setNames(
      rep("High income", 16), iso16)),
    unknown = wb_countries_text(income = c(FRA = "Very high income")),
    few = wb_countries_text(drop = c(iso16, "FRA", "DEU", "ITA", "ESP")))
  for (nm in names(bad)) {
    local({
      local_classification_env("2027-07-03", bad[[nm]])
      expect_error(update_classifications(),
                   class = "countryatlas_classification_invalid", label = nm)
      expect_false(file.exists(countryatlas:::classification_cache_file()))
    })
  }
  # With caching off there is nowhere to keep it: refused before any request.
  local({
    seen <- local_classification_env("2027-07-03")
    withr::local_options(countryatlas.cache_dir = "")
    expect_error(update_classifications(), "no cache")
    expect_identical(seen$urls, character())
  })
  # A response that is not the economy list at all.
  local_classification_env("2027-07-03", "<html>busy</html>")
  expect_error(update_classifications(), class = "countryatlas_classification_invalid")
})
