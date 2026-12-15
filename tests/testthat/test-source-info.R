test_that("source_info() reads and source_info<- writes the record", {
  skip_slow_on_cran()
  d <- data.frame(iso3c = c("FRA", "DEU"), rate = c(7.3, 3.1), n = 1:2)
  expect_identical(nrow(source_info(d)), 0L)
  expect_identical(names(source_info(d)), c(countryatlas:::SOURCE_INFO_COLS,
                                            "modified"))
  source_info(d) <- data.frame(column = "rate", source = "My survey", unit = "%")
  info <- source_info(d)
  expect_identical(info$column, "rate")
  expect_identical(info$unit, "%")
  expect_true(is.na(info$vintage))
  # A second column adds to the record; describing one again replaces it.
  source_info(d) <- data.frame(column = "n", source = "Census")
  expect_identical(source_info(d)$column, c("rate", "n"))
  source_info(d) <- data.frame(column = "rate", source = "Revised survey")
  expect_identical(source_info(d)$source[source_info(d)$column == "rate"],
                   "Revised survey")
  source_info(d) <- NULL
  expect_identical(nrow(source_info(d)), 0L)
  expect_error(source_info(d) <- data.frame(column = "nope"), "nope")
  expect_error(source_info(d) <- data.frame(src = "x"), "column")
  expect_error(source_info(d) <- data.frame(column = "rate", colour = "red"),
               "colour")
  v <- 1:3
  expect_error(source_info(v) <- data.frame(column = "x"), "data frame")
})

test_that("which dplyr verbs keep the record is pinned", {
  # The record is an attribute. dplyr keeps a data frame's attributes through
  # dplyr_reconstruct() and drops them in summarise(); if dplyr changes that,
  # this test says so before a user finds a map that lost its source.
  d <- tibble::tibble(iso3c = c("FRA", "DEU", "JPN"), region = c("E", "E", "A"),
                      v = 1:3)
  source_info(d) <- data.frame(column = "v", source = "s")
  keeps <- function(x) nrow(source_info(x)) == 1L
  expect_true(keeps(dplyr::filter(d, v > 1)))
  expect_true(keeps(dplyr::mutate(d, w = v * 2)))
  expect_true(keeps(dplyr::arrange(d, v)))
  expect_true(keeps(dplyr::select(d, iso3c, v)))
  expect_true(keeps(dplyr::left_join(d, tibble::tibble(iso3c = "FRA", z = 1),
                                     by = "iso3c")))
  expect_false(keeps(dplyr::summarise(dplyr::group_by(d, region), v = sum(v))))
})

test_that("country_data() and attach_geometry() carry the record", {
  local_fixture_http(list("/indicator/NY.GDP.PCAP.KD" = "wb-NY.GDP.PCAP.KD.json"))
  cd <- country_data(2020, c(gdp = "NY.GDP.PCAP.KD"), cache = FALSE,
                     classify = character())
  info <- source_info(cd)
  expect_identical(info$column, "gdp")
  expect_identical(info$indicator, "NY.GDP.PCAP.KD")
  expect_identical(info$unit, "constant 2015 US$")
  g <- attach_geometry(cd, geometry = "polygon")
  expect_identical(source_info(g)$column, "gdp")
})

test_that("a map names its data's source in provenance and the caption", {
  skip_slow_on_cran()
  snap <- countryatlas::world_snapshot$countries
  source_info(snap) <- data.frame(
    column = "gdp_per_capita", source = "wdi", indicator = "NY.GDP.PCAP.KD",
    unit = "constant 2015 US$", vintage = "2026-07", fetched_at = "2026-10-01")
  g <- attach_geometry(snap, geometry = "polygon")
  p <- world_map(g, gdp_per_capita, footnote = "auto")
  prov <- map_provenance(p)
  expect_identical(prov$sources[[1]]$indicator, "NY.GDP.PCAP.KD")
  out <- cli::ansi_strip(paste(utils::capture.output(print(prov), type = "message"),
                               collapse = " "))
  expect_match(out, "World Bank WDI NY.GDP.PCAP.KD (constant 2015 US$), release 2026-07, fetched 2026-10-01",
               fixed = TRUE)
  expect_match(gg_caption_of(p), "Source: World Bank WDI, release 2026-07.",
               fixed = TRUE)
  # No record, no source line: the caption is the coverage line alone.
  bare <- countryatlas::world_snapshot$countries
  source_info(bare) <- NULL
  p0 <- world_map(attach_geometry(bare, geometry = "polygon"),
                  gdp_per_capita, footnote = "auto")
  expect_false(grepl("Source:", gg_caption_of(p0), fixed = TRUE))
  expect_identical(nrow(map_provenance(p0)$sources[[1]]), 0L)
  # The bundled snapshot carries its own record, so its map names its source.
  ps <- world_map(attach_geometry(countryatlas::world_snapshot$countries,
                                  geometry = "polygon"),
                  gdp_per_capita, footnote = "auto")
  expect_match(gg_caption_of(ps), "Source: World Bank WDI", fixed = TRUE)
})

test_that("a record notices when its column no longer holds its values", {
  skip_slow_on_cran()
  rlang::local_options(rlib_message_verbosity = "verbose")
  snap <- countryatlas::world_snapshot$countries
  # An unmodified frame: every record checks out, and the map is as in 4.0.0.
  expect_false(any(source_info(snap)$modified))
  p0 <- world_map(attach_geometry(snap), gdp_per_capita)
  expect_identical(ggplot2::get_labs(p0)$fill,
                   "GDP per capita\n(constant 2015 US$)")
  cap <- function(p) gsub("\n", " ", ggplot2::get_labs(p)$caption)
  expect_match(cap(p0), "Source: World Bank WDI, release 2026-07.", fixed = TRUE)
  # A column divided by 1,000 kept its "constant 2015 US$" legend.
  d <- dplyr::mutate(snap, gdp_per_capita = gdp_per_capita / 1000)
  si <- source_info(d)
  expect_identical(si$modified[si$column == "gdp_per_capita"], TRUE)
  expect_false(any(si$modified[si$column != "gdp_per_capita"]))
  expect_message(p <- world_map(attach_geometry(d), gdp_per_capita),
                 class = "countryatlas_source_modified")
  expect_identical(ggplot2::get_labs(p)$fill, "gdp_per_capita")
  expect_match(cap(p), "Source: World Bank WDI (modified), release 2026-07.",
               fixed = TRUE)
  expect_match(ggplot2::get_alt_text(p), "gdp_per_capita by country",
               fixed = TRUE)
  expect_false(grepl("US$", ggplot2::get_alt_text(p), fixed = TRUE))
  # The citation still names the origin, annotated.
  d2 <- dplyr::mutate(snap, gdp_per_capita = life_expectancy)
  cit <- suppressMessages(map_citation(world_map(attach_geometry(d2),
                                                 gdp_per_capita)))
  expect_match(cit[1], "NY.GDP.PCAP.KD", fixed = TRUE)
  expect_match(cit[1], "values transformed after download", fixed = TRUE)
  printed <- cli::ansi_strip(paste(
    utils::capture.output(print(map_provenance(p)), type = "message"),
    collapse = " "))
  expect_match(printed, "values transformed after download", fixed = TRUE)
  # filter(), arrange() and select() keep the full record, unmodified.
  f <- snap |> dplyr::filter(region == "South Asia") |>
    dplyr::arrange(dplyr::desc(gdp_per_capita)) |>
    dplyr::select(iso3c, country, gdp_per_capita)
  expect_identical(source_info(f)$modified, FALSE)
  # A renamed column's record describes nothing and is left out.
  r <- dplyr::rename(snap, gdp = gdp_per_capita)
  expect_false("gdp_per_capita" %in% source_info(r)$column)
  expect_false("gdp" %in% source_info(r)$column)
  # A value set to missing is a value dropped, not a value changed; a value
  # filled in where the record had none is not the provider's figure.
  na <- snap
  na$gdp_per_capita[1:5] <- NA
  expect_identical(source_info(na)$modified[1], FALSE)
  gap <- which(is.na(snap$gdp_per_capita))[1]
  filled <- snap
  filled$gdp_per_capita[gap] <- 1
  expect_identical(source_info(filled)$modified[1], TRUE)
  # source_info<- gives a derived column its own record, checked from then on.
  source_info(d) <- data.frame(column = "gdp_per_capita", source = "Mine",
                               unit = "thousand US$")
  si <- source_info(d)
  expect_identical(si$modified[si$column == "gdp_per_capita"], FALSE)
  expect_identical(ggplot2::get_labs(world_map(attach_geometry(d),
                                               gdp_per_capita))$fill,
                   "gdp_per_capita")
  # A record read from one frame can be written onto another.
  e <- snap[, c("iso3c", "gdp_per_capita")]
  source_info(e) <- source_info(snap)[1, ]
  expect_identical(source_info(e)$source, "wdi")
})

test_that("a record's check survives the verbs that rebuild a frame", {
  skip_slow_on_cran()
  snap <- countryatlas::world_snapshot$countries
  d <- dplyr::mutate(snap, gdp_per_capita = gdp_per_capita * 2)
  # attach_geometry() rebuilds the frame from the geometry, on both backends;
  # the copy travels with the record, so the change is still seen.
  for (g in c("polygon", "sf")) {
    if (identical(g, "sf")) skip_if_not_installed("sf")
    a <- suppressWarnings(attach_geometry(d, geometry = g))
    si <- source_info(a)
    expect_identical(si$modified[si$column == "gdp_per_capita"], TRUE)
    expect_identical(si$modified[si$column == "population"], FALSE)
  }
  # classify_countries() writes fresh records only for its own columns.
  cl <- classify_countries(dplyr::select(d, -income), "income", as_of = 2024)
  si <- source_info(cl)
  expect_identical(si$modified[si$column == "gdp_per_capita"], TRUE)
  expect_identical(si$modified[si$column == "income"], FALSE)
  # A panel is keyed on the year as well; dropping the year keeps the check.
  pan <- dplyr::bind_rows(dplyr::mutate(snap, year = 2023L),
                          dplyr::mutate(snap, year = 2024L))
  pan <- countryatlas:::set_source_info(pan, source_info(snap)[1:2, 1:10])
  expect_false(any(source_info(pan)$modified))
  one <- dplyr::select(dplyr::filter(pan, year == 2024L), -year)
  expect_identical(source_info(one)$modified, c(FALSE, FALSE))
  one$population <- one$population + 1
  expect_identical(source_info(one)$modified, c(FALSE, TRUE))
  # No codes to key on: nothing to compare, so NA.
  nokey <- countryatlas:::set_source_info(
    data.frame(v = 1:3), countryatlas:::source_info_rows("v", source = "x"))
  expect_identical(source_info(nokey)$modified, NA)
  # The zero-row leg.
  z <- snap[0, ]
  expect_identical(nrow(source_info(z)), 6L)
  expect_type(source_info(data.frame())$modified, "logical")
})
