# Internal-consistency checks on the bundled datasets. They are the package's
# core asset and are rebuilt by hand from data-raw/, so a bad rebuild would
# otherwise only surface as wrong maps. All offline and deterministic.

known_iso3c <- function() {
  c(unique(stats::na.omit(countrycode::codelist$iso3c)), "XKX")
}

test_that("country_meta is a clean one-row-per-country table", {
  cm <- countryatlas::country_meta
  expect_equal(anyDuplicated(cm$iso3c), 0L)
  expect_false(anyNA(cm$iso3c))
  expect_length(setdiff(cm$iso3c, known_iso3c()), 0L)
  expect_true(all(is.na(cm$centroid_lon) | abs(cm$centroid_lon) <= 180))
  expect_true(all(is.na(cm$centroid_lat) | abs(cm$centroid_lat) <= 90))
  expect_true(all(is.na(cm$capital_lon) | abs(cm$capital_lon) <= 180))
  expect_true(all(is.na(cm$capital_lat) | abs(cm$capital_lat) <= 90))
  expect_true(all(is.na(cm$area_km2) | cm$area_km2 > 0))
  expect_true(is.logical(cm$landlocked))
  # Every range check above is of the form `is.na(x) | in_range(x)`, which is
  # what lets a country with no capital through -- and which also passes
  # vacuously if a column is entirely NA. A data-prep bug that blanked one would
  # not fail any assertion above it, so pin the coverage too. Measured shares
  # are 96% for the centroids and area and 84% for the capitals.
  for (col in c("centroid_lon", "centroid_lat", "area_km2")) {
    expect_gt(mean(!is.na(cm[[col]])), 0.9)
  }
  for (col in c("capital_lon", "capital_lat")) {
    expect_gt(mean(!is.na(cm[[col]])), 0.75)
  }
})

test_that("country_meta$area_km2 is anchored to real areas, not just positive", {
  # Nothing pinned this column numerically: the assertions were `> 0` and
  # ">90% non-NA", both of which a 179x-inflated value passes happily. And the
  # formula that produced it lived in data-raw/build_datasets.R as a *copy* of
  # the package's ring_area_km2() that had silently missed the antimeridian
  # fix -- the two failure modes being a wrapped ring measuring 179x too large
  # and a polar cap cancelling to ~0. Either would sail through the old checks.
  #
  # Tolerances are wide on purpose. These come from Natural Earth's 1:50m
  # coastlines and exclude or include disputed ground by its own conventions,
  # so they are not expected to match a gazetteer exactly; 10% is far tighter
  # than any plausible formula bug and far looser than the legitimate
  # disagreement. France is metropolitan France, as in ISO 3166: its overseas
  # departments have rows of their own.
  cm <- countryatlas::country_meta
  area <- stats::setNames(cm$area_km2, cm$iso3c)
  expected <- c(RUS = 17098246, CAN = 9984670, USA = 9833520, CHN = 9596960,
                BRA = 8515767, AUS = 7692024, FRA = 551695, DEU = 357022,
                JPN = 377975, EGY = 1001450)
  for (iso in names(expected)) {
    expect_lt(abs(area[[iso]] / expected[[iso]] - 1), 0.10,
              label = paste("country_meta area for", iso))
  }
  # The whole land surface, as a check that nothing is inflated in aggregate.
  # Earth's land area is ~1.489e8 km^2; the polygon backend covers most of it,
  # and Antarctica is not an ISO country here.
  expect_lt(sum(area, na.rm = TRUE), 1.6e8)
  expect_gt(sum(area, na.rm = TRUE), 1.1e8)
  # And no single country may exceed the largest real one by much -- the shape
  # a wrap bug takes.
  expect_lt(max(area, na.rm = TRUE), 2e7)
})

test_that("the data-raw area formula still matches the package's", {
  # data-raw/build_datasets.R keeps a standalone copy of ring_area_km2() so it
  # can run without the package installed. A copy that is allowed to drift is a
  # fork, and this one had become one. The build script self-checks now; this
  # asserts it from the other side, so a change to the package copy alone fails
  # here rather than at the next data rebuild.
  skip_if_no_source_tree()
  src <- readLines("../../data-raw/build_datasets.R")
  a <- grep("^ring_area_km2 <- function", src)
  expect_length(a, 1L)
  close <- grep("^[}]$", src)
  b <- close[close > a][1]
  env <- new.env()
  eval(parse(text = paste(src[a:b], collapse = "
")), envir = env)
  build_copy <- env$ring_area_km2
  lons <- seq(-180, 179, by = 1)
  rings <- list(
    list(c(0, 2, 2, 0), c(0, 0, 2, 2)),            # equatorial square
    list(c(179, -179, -179, 179), c(0, 0, 2, 2)),  # the same, wrapped
    list(lons, rep(-80, length(lons))),            # polar cap
    list(c(0, 10, 10, 0), c(40, 40, 50, 50))       # mid-latitude box
  )
  for (r in rings) {
    expect_equal(build_copy(r[[1]], r[[2]]),
                 countryatlas:::ring_area_km2(r[[1]], r[[2]]))
  }
})

test_that("country_meta centroids still agree with polygon_centroids()", {
  skip_slow_on_cran()
  # The bundled centroids were built with the same largest-piece rule the live
  # geometry uses; drift between the two would silently change
  # distance_between() / bubble_map() placement.
  live <- world_geometry("centroids", geometry = "polygon")
  cm <- countryatlas::country_meta[, c("iso3c", "centroid_lon", "centroid_lat")]
  both <- merge(as.data.frame(cm), as.data.frame(live), by = "iso3c",
                suffixes = c("_meta", "_live"))
  expect_gt(nrow(both), 150L)
  gap <- countryatlas:::haversine_km(
    both$centroid_lon_meta, both$centroid_lat_meta,
    both$centroid_lon_live, both$centroid_lat_live
  )
  expect_true(all(is.na(gap) | gap < 1))
})

test_that("country_groups_tbl memberships are well formed", {
  g <- countryatlas::country_groups_tbl
  expect_false(anyNA(g$iso3c))
  expect_length(setdiff(g$iso3c, known_iso3c()), 0L)
  expect_equal(anyDuplicated(g[, c("group", "iso3c")]), 0L)
  expect_true(all(nzchar(g$country) & !is.na(g$country)))
  # The group list ?country_groups documents must be exactly what ships.
  expect_setequal(
    unique(g$group),
    c("EU", "OECD", "G7", "G20", "BRICS", "ASEAN", "EFTA", "Commonwealth",
      "OPEC", "EuroZone", "NATO", "Nordic", "Visegrad", "Mercosur", "GCC",
      "SCO", "CPTPP", "RCEP", "EAC", "SADC", "APEC", "ArabLeague",
      "AU", "ECOWAS", "CARICOM", "PIF")
  )
  # Groups whose size is fixed by name or treaty.
  expect_equal(sum(g$group == "G7"), 7L)
  expect_equal(sum(g$group == "EU"), 27L)
  expect_equal(sum(g$group == "Visegrad"), 4L)
  expect_equal(sum(g$group == "Nordic"), 5L)
})

test_that("world_tiles is a valid one-country-per-cell grid", {
  wt <- countryatlas::world_tiles
  expect_equal(anyDuplicated(wt$iso3c), 0L)
  expect_length(setdiff(wt$iso3c, known_iso3c()), 0L)
  # Two countries sharing a cell would silently overplot in tile_map().
  expect_equal(anyDuplicated(wt[, c("row", "col")]), 0L)
  expect_true(all(wt$row >= 1L & wt$col >= 1L))
  # The HIGH side was unchecked, and the search that places a blocked country
  # scanned to col0 + radius: a country at col0 = 40 could be emitted at col
  # 41, outside the 40x24 grid this dataset documents and tile_map() draws.
  # Only the (0, 0) fallthrough and the collisions above were covered.
  expect_true(all(wt$row <= 24L))
  expect_true(all(wt$col <= 40L))
  # No country may sit at the old fallthrough position either.
  expect_equal(sum(wt$row == 0L | wt$col == 0L), 0L)
})

test_that("world_tiles places each country near its real position", {
  # The layout is only useful if a country's cell is roughly where the country
  # is. Nothing checked that: `break` inside the placement scan left only the
  # inner loop, so a displaced country was re-placed at the *last* free cell in
  # the search square rather than the first, and each cell claimed on the way
  # stayed marked occupied for nobody -- 129 of 368 cells wasted, which pushed
  # later countries further still. Mean displacement was 1.9 cells with a
  # worst case of 7.1; it is now 0.9 and 2.8.
  wt <- countryatlas::world_tiles
  cm <- countryatlas::country_meta
  both <- merge(as.data.frame(wt), as.data.frame(cm[, c("iso3c", "centroid_lon",
                                                        "centroid_lat")]),
                by = "iso3c")
  expect_gt(nrow(both), 200L)
  # The same binning build_tiles() uses, so this compares like with like.
  col0 <- as.integer(cut(both$centroid_lon, breaks = 40, labels = FALSE))
  row0 <- as.integer(cut(-both$centroid_lat, breaks = 24, labels = FALSE))
  disp <- sqrt((both$row - row0)^2 + (both$col - col0)^2)
  expect_lt(mean(disp), 1.2)
  expect_lt(max(disp), 4)
  # And most countries land exactly on their own cell.
  expect_gt(mean(disp == 0), 0.35)
})

test_that("country_timeline's two directions agree wherever a code exists", {
  skip_slow_on_cran()
  # It reads historical_codes both ways ("what did the USSR become" and "what
  # was Estonia part of"), so the two readings have to agree. They can only
  # agree where the predecessor has a code: both columns hold iso3c, and ISO
  # 3166-3 starts at 1974. Pin the split so a new entity either carries a code
  # or updates ?country_timeline's note about it.
  hc <- countryatlas::historical_codes
  ents <- unique(hc[, c("historical", "iso3c_hist", "dissolved")])
  codeless <- ents$historical[is.na(ents$iso3c_hist)]
  expect_setequal(codeless,
                  c("United Arab Republic", "Tanganyika", "Zanzibar"))
  # ...and every codeless one predates ISO 3166-3.
  expect_true(all(ents$dissolved[is.na(ents$iso3c_hist)] < 1974))
  # The coded ones do round-trip: each successor names the entity back.
  coded <- ents$historical[!is.na(ents$iso3c_hist)]
  expect_gt(length(coded), 0L)
  for (e in coded) {
    hist_code <- unique(hc$iso3c_hist[hc$historical == e])
    succ <- unique(hc$iso3c[hc$historical == e])
    tl <- suppressWarnings(country_timeline(succ, origin = "iso3c"))
    for (k in seq_along(succ)) {
      expect_true(hist_code %in% tl$predecessors[[k]],
                  label = paste(e, "->", succ[k], "-> back"))
    }
  }
})

test_that("historical_codes and historical_aliases() stay in step", {
  skip_slow_on_cran()
  hc <- countryatlas::historical_codes
  expect_length(setdiff(hc$iso3c, known_iso3c()), 0L)
  expect_false(anyNA(hc$iso3c))
  expect_true(all(hc$dissolved >= 1945 & hc$dissolved <= 2011))
  expect_equal(anyDuplicated(hc[, c("historical", "iso3c")]), 0L)
  aliases <- countryatlas:::historical_aliases()
  # Every entity must be reachable by name, and every alias must resolve.
  expect_true(all(tolower(unique(hc$historical)) %in% names(aliases)))
  expect_true(all(unname(aliases) %in% hc$historical))
  # The stored successor name must match what convert_country() would give.
  expect_equal(hc$country,
               convert_country(hc$iso3c, to = "country", origin = "iso3c",
                               warn = FALSE))
})

test_that("common_indicators is a clean catalogue", {
  ci <- countryatlas::common_indicators
  expect_equal(anyDuplicated(ci$name), 0L)
  expect_equal(anyDuplicated(ci$code), 0L)
  expect_true(all(grepl("^[A-Z]{2}\\.", ci$code)))
  expect_true(all(nzchar(ci$description)))
})

test_that("world_snapshot matches its documented shape and plausible ranges", {
  ws <- countryatlas::world_snapshot
  expect_setequal(names(ws), c("countries", "sf", "year"))
  expect_length(ws$year, 1L)
  expect_gte(ws$year, 1960)
  # ?world_snapshot states sf is NULL in the released package.
  expect_null(ws$sf)
  sc <- ws$countries
  expect_equal(anyDuplicated(sc$iso3c), 0L)
  expect_length(setdiff(sc$iso3c, known_iso3c()), 0L)
  expect_true(all(is.na(sc$gdp_per_capita) | sc$gdp_per_capita > 0))
  expect_true(all(is.na(sc$population) | sc$population > 0))
  expect_true(all(is.na(sc$life_expectancy) |
                    (sc$life_expectancy > 0 & sc$life_expectancy < 100)))
  expect_true(all(is.na(sc$co2_per_capita) | sc$co2_per_capita >= 0))
  # Same vacuity guard as country_meta above: an all-NA column satisfies every
  # `is.na(x) | ...` range test. Measured: population and life_expectancy are
  # complete, co2 94%, gdp 89%.
  for (col in c("population", "life_expectancy")) {
    expect_equal(sum(is.na(sc[[col]])), 0L)
  }
  expect_gt(mean(!is.na(sc$co2_per_capita)), 0.85)
  expect_gt(mean(!is.na(sc$gdp_per_capita)), 0.8)
  expect_true(is.factor(sc$income))
  expect_setequal(levels(sc$income), countryatlas:::income_levels())
})

test_that("the override table maps only to codes the package can resolve", {
  ov <- country_overrides()
  expect_equal(anyDuplicated(names(ov)), 0L)
  expect_true(all(nzchar(names(ov))))
  expect_length(setdiff(unname(ov), known_iso3c()), 0L)
  # Every target must survive the package's own iso3c round-trip.
  expect_false(anyNA(countryatlas:::wdj_to_iso3c(unname(ov), origin = "iso3c")))
})

test_that("data-raw/ still rebuilds the hand-curated datasets byte for byte", {
  skip_slow_on_cran()
  # country_groups_history and disputed_territories are curated by hand in
  # data-raw/, so the script is the source of truth and drift can happen in
  # either direction: editing the .rda without the script, or the script
  # without rebuilding. The override snapshot below is already pinned for the
  # same reason; these two were not, and both scripts are self-contained
  # (tibble/dplyr/countrycode, no network), so re-running them is cheap.
  # data-raw is .Rbuildignore'd, so this only runs from a source checkout.
  rebuild <- function(script, objname) {
    path <- testthat::test_path("..", "..", "data-raw", script)
    skip_if_not(file.exists(path), "data-raw/ not present (installed package)")
    # Drop the script's `usethis::use_data()` call before evaluating anything,
    # so this can never write to data/. Stubbing it with a local `usethis`
    # object does NOT work: `::` resolves through the namespace and ignores
    # any variable of that name, so an earlier version of this test silently
    # overwrote data/disputed_territories.rda with whatever the script built.
    code <- parse(path)
    writes <- vapply(code, function(e) {
      is.call(e) && grepl("use_data", paste(deparse(e[[1]]), collapse = ""),
                          fixed = TRUE)
    }, logical(1))
    expect_true(any(writes))   # if the script stops writing, this test is moot
    # The scripts call library(tibble)/library(dplyr), which attach globally
    # and would stay attached for every test file that runs after this one --
    # masking stats::filter and stats::lag session-wide. Put the search path
    # back the way it was found.
    attached_before <- search()
    on.exit({
      for (pkg in setdiff(search(), attached_before)) {
        try(detach(pkg, character.only = TRUE, unload = FALSE), silent = TRUE)
      }
    }, add = TRUE)
    env <- new.env(parent = globalenv())
    # From the package root, which is where every data-raw script documents
    # being run from ("Run from the package root with the package dependencies
    # available"). They read sibling files by relative path --
    # source("data-raw/overrides_snapshot.R"), load("data/...rda") -- so
    # evaluating them from tests/testthat/ fails on the path rather than on
    # anything this test is about.
    withr::local_dir(test_path("..", ".."))
    # The scripts end with their own stopifnot() checks, so drift can surface
    # as an evaluation error rather than a mismatch below. Catch it and say
    # what happened -- otherwise the failure reads as a bare assertion from
    # inside data-raw/ with no hint that a rebuild diverged.
    err <- tryCatch({
      for (e in code[!writes]) {
        suppressMessages(suppressWarnings(eval(e, envir = env)))
      }
      NULL
    }, error = function(e) conditionMessage(e))
    if (!is.null(err)) {
      fail(paste0("data-raw/", script, " no longer runs, so it cannot rebuild ",
                  objname, ": ", err))
      return(NULL)
    }
    get(objname, envir = env)
  }

  for (case in list(c("country_groups_history.R", "country_groups_history"),
                    c("disputed_territories.R", "disputed_territories"))) {
    rebuilt <- rebuild(case[1], case[2])
    if (is.null(rebuilt)) next          # rebuild() already recorded the failure
    shipped <- get(case[2])
    expect_equal(as.data.frame(rebuilt), as.data.frame(shipped), info = case[1])
  }
})

test_that("the data-raw override snapshot is still in sync with country_overrides()", {
  skip_slow_on_cran()
  # data-raw/overrides_snapshot.R keeps a standalone copy so the dataset build
  # does not depend on the installed package. Its header says "keep in sync",
  # which a comment cannot enforce -- drift here would silently change
  # country_meta / world_tiles on the next rebuild. data-raw is
  # .Rbuildignore'd, so this only runs from a source checkout.
  path <- testthat::test_path("..", "..", "data-raw", "overrides_snapshot.R")
  skip_if_not(file.exists(path), "data-raw/ not present (installed package)")
  env <- new.env(parent = globalenv())
  sys.source(path, envir = env)
  snapshot <- get("wdj_overrides_snapshot", envir = env)()
  live <- country_overrides()
  expect_setequal(names(snapshot), names(live))
  expect_equal(snapshot[order(names(snapshot))], live[order(names(live))])
})

test_that("the override table is ASCII, so it matches in any locale", {
  # Accented spellings rely on countrycode's own matching, which needs a UTF-8
  # locale; the ASCII spellings in this table resolve everywhere, which is why
  # they are the ones curated here. Non-ASCII names would silently stop
  # matching under LC_CTYPE=C.
  ov <- country_overrides()
  expect_false(any(grepl("[^ -~]", names(ov))))
  expect_false(any(grepl("[^ -~]", unname(ov))))
  # The de-accented spellings the table exists to cover must all resolve.
  deaccented <- c("Curacao", "Saint Barthelemy", "Micronesia", "Canary Islands",
                  "Azores", "Kosovo")
  expect_false(anyNA(convert_country(deaccented, warn = FALSE)))
})

test_that("map-ready frames are reduced to one row per country everywhere", {
  skip_slow_on_cran()
  # Natural Earth gives divided countries two rows sharing one iso3c (Cyprus at
  # 110m), and an sf frame has no `group` column -- so code that gated
  # de-duplication on `group` silently double-counted them.
  skip_if_no_sf_geometry()
  snap <- countryatlas::world_snapshot$countries
  sfd <- attach_geometry(snap, geometry = "sf")
  expect_gt(nrow(sfd), dplyr::n_distinct(sfd$iso3c))    # duplicates exist
  dd <- dplyr::distinct(tibble::as_tibble(sfd), .data$iso3c, .keep_all = TRUE)

  # correlate_indicators: `n` must count countries, not geometry rows.
  expect_equal(as.data.frame(correlate_indicators(sfd)),
               as.data.frame(correlate_indicators(dd)))
  # audit_coverage: `n` and every NA rate likewise.
  expect_equal(audit_coverage(sfd)$na_rates, audit_coverage(dd)$na_rates)
  expect_equal(unique(audit_coverage(sfd)$na_rates$n),
               dplyr::n_distinct(sfd$iso3c))

  # bubble_map(geometry = "sf") must draw one bubble per country it has a value
  # for, as the polygon path already guaranteed -- never one per geometry
  # piece, and never an invisible point for a country with no value (which
  # ggplot2 drops at draw time with a bare "Removed n rows").
  p_sf <- suppressWarnings(bubble_map(snap, population, geometry = "sf"))
  built <- ggplot2::ggplot_build(p_sf)
  pts <- built$data[[length(built$data)]]
  expect_lte(nrow(pts), dplyr::n_distinct(sfd$iso3c))
  expect_false(anyNA(pts$size))
  # The count drawn is exactly the count claimed.
  expect_equal(nrow(pts),
               attr(p_sf, "countryatlas_provenance")$coverage$n_shown)
})

test_that("distance_between returns NA exactly where a centroid is missing", {
  # Documented in ?distance_between: country_meta has no centroid for a handful
  # of small territories. Asserted as a property, so a future data rebuild that
  # adds them makes this test fail and prompt a doc update rather than silently
  # diverging.
  meta <- countryatlas::country_meta
  has_centroid <- meta$iso3c[!is.na(meta$centroid_lon) & !is.na(meta$centroid_lat)]
  no_centroid <- setdiff(meta$iso3c, has_centroid)

  # A pair of well-covered countries gives a real distance.
  expect_gt(distance_between("FRA", "DEU", origin = "iso3c"), 0)
  # Codes with a row but no centroid give NA.
  if (length(no_centroid)) {
    expect_true(all(is.na(distance_between(no_centroid, "FRA", origin = "iso3c"))))
  }
  # Kosovo, which countrycode does not carry, has a curated row and centroid:
  # Pristina is about 240 km from Belgrade, and the centroids are closer.
  expect_equal(convert_country("Kosovo", to = "iso3c"), "XKX")
  expect_true("XKX" %in% meta$iso3c)
  d_ks <- distance_between("Kosovo", "Serbia")
  expect_gt(d_ks, 100)
  expect_lt(d_ks, 300)
  # Every code that DOES have a centroid gives a finite distance.
  sample_codes <- utils::head(has_centroid, 40)
  expect_false(anyNA(distance_between(sample_codes, "FRA", origin = "iso3c")))
})

test_that("world_tiles is exactly the country_meta rows that have a centroid", {
  # ?world_tiles documents the grid as "one row for each of the 239 countries in
  # country_meta that has a bundled centroid", naming the 10 omissions. Pin the
  # relationship so a data rebuild that adds a centroid fails here and prompts
  # the doc update, rather than silently making the list wrong.
  meta <- countryatlas::country_meta
  tiles <- countryatlas::world_tiles
  has_centroid <- meta$iso3c[!is.na(meta$centroid_lon) & !is.na(meta$centroid_lat)]
  expect_setequal(tiles$iso3c, has_centroid)
  expect_length(setdiff(tiles$iso3c, meta$iso3c), 0L)
  expect_false(any(duplicated(tiles$iso3c)))
  expect_false(any(duplicated(tiles[, c("row", "col")])))   # an equal-area grid
})

# Round-trip and self-consistency invariants for the code tables. Nothing here
# is currently broken -- these exist because a countrycode update or an edit to
# the override table could break any of them silently, and the whole package
# rests on these mappings being coherent.

test_that("codes round-trip through every invertible scheme", {
  skip_slow_on_cran()
  all3 <- sort(unique(stats::na.omit(countryatlas::country_meta$iso3c)))
  expect_gt(length(all3), 200L)
  for (sch in list(c("iso2c", "iso2c"), c("country", "country.name"),
                   c("iso3n", "iso3n"))) {
    # Kosovo has a user-assigned alpha-2 and alpha-3 code but no ISO 3166
    # numeric one, so it has nothing to round-trip through iso3n.
    codes <- if (identical(sch[1], "iso3n")) setdiff(all3, "XKX") else all3
    fwd <- suppressWarnings(convert_country(codes, to = sch[1], origin = "iso3c"))
    back <- suppressWarnings(convert_country(fwd, to = "iso3c", origin = sch[2]))
    expect_false(anyNA(fwd), info = sch[1])       # every code has a value
    expect_equal(back, codes, info = sch[1])      # and it maps back
  }
  # The iso2c the package writes for Kosovo reads back, through every verb
  # that resolves codes.
  expect_identical(convert_country("XK", origin = "iso2c"), "XKX")
  expect_identical(standardize_country(data.frame(c = "xk "), c,
                                       origin = "iso2c")$iso3c, "XKX")
})

test_that("the override table is internally consistent", {
  ov <- country_overrides()
  known <- countryatlas:::wdj_known_iso3c()
  expect_gt(length(ov), 0L)
  # Every target is a real code, so an override cannot introduce a phantom one.
  expect_true(all(unname(ov) %in% known))
  # Keys stay plain ASCII by design, so name matching does not depend on the
  # locale (?country_overrides documents this).
  expect_false(any(grepl("[^ -~]", names(ov))))
  # And each key actually resolves to the target it declares.
  expect_equal(unname(suppressWarnings(countryatlas:::wdj_to_iso3c(names(ov)))),
               unname(ov))
})

test_that("every bundled table refers only to known codes", {
  # Enumerated from the package, not listed by hand. The hand-written list was
  # written for 2.0.0 and silently skipped country_groups_history and
  # disputed_territories when 3.0.0 added them -- which is exactly how a new
  # table ends up with no referential check at all. Discovering the tables
  # means the next one is covered the day it lands.
  # Former economies (YUG, CSK, SUN, SCG, ANT) are classified in
  # country_classifications under codes ISO 3166-1 has retired; they are known
  # to the package through historical_codes, and only there.
  known <- c(countryatlas:::wdj_known_iso3c(),
             stats::na.omit(countryatlas::historical_codes$iso3c_hist))
  items <- utils::data(package = "countryatlas")$results[, "Item"]
  # `world_snapshot` is a list of frames, so recurse one level.
  seen <- character(0)
  walk <- function(x, nm) {
    if (is.data.frame(x)) {
      if ("iso3c" %in% names(x)) {
        seen <<- c(seen, nm)
        expect_length(
          setdiff(unique(stats::na.omit(x[["iso3c"]])), known), 0L)
      }
    } else if (is.list(x)) {
      for (n in names(x)) walk(x[[n]], paste0(nm, "$", n))
    }
  }
  for (d in items) walk(get(d, envir = asNamespace("countryatlas")), d)
  # Guard the guard: if discovery silently found nothing, the loop above would
  # pass vacuously.
  expect_gte(length(seen), 7L)
  expect_true("country_groups_history" %in% seen)
  expect_true("disputed_territories" %in% seen)
})

# Claims the vignettes make in prose. R CMD check runs their code but never
# checks that the surrounding text is true, so these would drift silently and
# the documentation would start lying to readers.

test_that("the README stays short, and runs what it shows", {
  # The owner's standard: the title with the logo floated right on the same
  # line, then the badges and one bold line; three real examples; setup in four
  # steps with the tips beside them; under about 70 lines. The 3.0.0 README had
  # grown to 470. The tone is the owner's too: an inviting first page, so no
  # warning-style emoji, nothing centred, and no wording that reads as a list
  # of hazards.
  skip_if_no_source_tree()
  skip_if_not(file.exists("../../README.Rmd"), "README.Rmd not present")
  rd <- readLines("../../README.Rmd", warn = FALSE, encoding = "UTF-8")
  expect_lt(length(rd), 75L)
  txt <- paste(rd, collapse = "\n")
  expect_true(any(grepl('^# countryatlas <img src="man/figures/logo.png" align="right"',
                        rd)))
  expect_false(grepl('align="center"', txt, fixed = TRUE))
  expect_match(txt, "## .*Setup")
  # U+26A0 warning sign, U+2757 / U+2755 exclamation marks, U+203C and U+2049
  # double exclamation, U+1F6A8 rotating light, U+26D4 no entry, U+1F6D1 stop
  # sign, U+2620 skull and crossbones, U+1F6AB prohibited.
  alarm <- c("\u26a0", "\u2757", "\u2755", "\u203c", "\u2049",
             "\U0001f6a8", "\u26d4", "\U0001f6d1", "\u2620", "\U0001f6ab")
  expect_false(any(vapply(alarm, grepl, logical(1), x = txt, fixed = TRUE)))
  expect_false(grepl(paste0(
    "gotcha|warning|beware|caveat|pitfall|footgun|watch out|limitation|",
    "known issue|danger|\\bbites?\\b|\\btraps?\\b|\\bnever\\b"),
    txt, ignore.case = TRUE
  ))
  # Every function it names is exported, so nothing it shows is stale.
  named <- unique(gsub("[`(]", "", regmatches(
    txt, gregexpr("`?[a-z][a-z0-9_]*\\(", txt))[[1]]))
  ours <- intersect(named, ls(asNamespace("countryatlas")))
  expect_true(all(ours %in% getNamespaceExports("countryatlas")))
  # And the examples it shows still say what it shows.
  d <- data.frame(country = c("Cote d'Ivoire", "Korea, Rep.", "Deutschland", "U.K."))
  expect_identical(standardize_country(d, country, add = "iso3c")$iso3c,
                   c("CIV", "KOR", "DEU", "GBR"))
  expect_identical(in_group(c("GBR", "GBR"), "EU", origin = "iso3c",
                            as_of = c(2016, 2021)), c(TRUE, FALSE))
})

test_that("the reference index lists every exported function", {
  # A new export that is in no section of the pkgdown reference is invisible
  # to anyone who browses the site. 3.0.0 pinned this to the README's verb
  # table; a 70-line README cannot list 120 exports, so it pins the index.
  # What pkgdown::check_pkgdown() checks, in base R so the test needs no
  # pkgdown: every page not marked internal has an alias in some section, and
  # every entry names a page.
  skip_if_no_source_tree()
  skip_if_not(file.exists("../../_pkgdown.yml"), "_pkgdown.yml not present")
  yml <- readLines("../../_pkgdown.yml", warn = FALSE)
  ref <- yml[seq(grep("^reference:", yml), length(yml))]
  stop_at <- grep("^[a-z_]+:", ref)[-1]
  if (length(stop_at)) ref <- ref[seq_len(stop_at[1] - 1L)]
  listed <- sub("^\\s*- ", "", grep("^\\s*- [A-Za-z0-9_.]+\\s*$", ref, value = TRUE))
  listed <- trimws(listed)
  pages <- lapply(list.files("../../man", pattern = "[.]Rd$", full.names = TRUE),
                  function(f) {
                    rd <- readLines(f, warn = FALSE)
                    list(file = basename(f),
                         internal = any(grepl("^\\\\keyword[{]internal[}]", rd)),
                         aliases = sub("^\\\\alias[{](.*)[}]$", "\\1",
                                       grep("^\\\\alias[{]", rd, value = TRUE)))
                  })
  public <- Filter(function(pg) !pg$internal, pages)
  unlisted <- vapply(public, function(pg) !any(pg$aliases %in% listed), logical(1))
  expect_identical(vapply(public[unlisted], `[[`, "", "file"), character(0))
  known <- unlist(lapply(pages, `[[`, "aliases"))
  expect_identical(setdiff(listed, known), character(0))
})

test_that("the dataset help pages' cross-dataset counts match the data", {
  # ?country_meta and ?world_snapshot carry four hand-maintained numbers about
  # how the two tables relate. That is the class of claim that already drifted
  # here once -- the README said common_indicators kept 20 series after this
  # release grew it to 22 -- and a data refresh is exactly what moves them.
  # Read the numbers out of the Rd and assert them against the data, so the
  # next refresh has to update the prose rather than quietly outdate it.
  skip_if_no_source_tree()
  rd_num <- function(file, pattern) {
    skip_if_not(file.exists(file), paste(file, "not present"))
    txt <- paste(readLines(file, warn = FALSE), collapse = " ")
    m <- regmatches(txt, regexpr(pattern, txt))
    expect_length(m, 1L)
    # The first run of digits in the match, not every digit in it: the
    # mismatch sentence carries two numbers ("38 of the 215 countries") and
    # stripping all non-digits concatenated them into 38215.
    as.integer(sub("^[^0-9]*([0-9]+).*$", "\\1", m))
  }
  # Paths are relative to tests/testthat/, as the README test above is.
  cm <- "../../man/country_meta.Rd"
  ws_rd <- "../../man/world_snapshot.Rd"

  # "38 of the 215 countries in world_snapshot"
  n_ws <- rd_num(cm, "of the [0-9]+ countries in")
  expect_equal(n_ws, nrow(world_snapshot$countries))

  n_diff <- rd_num(cm, "[0-9]+ of the [0-9]+ countries in")
  j <- merge(world_snapshot$countries[, c("iso3c", "country")],
             country_meta[, c("iso3c", "country")],
             by = "iso3c", suffixes = c("_wb", "_cc"))
  expect_equal(nrow(j), nrow(world_snapshot$countries))
  expect_equal(sum(j$country_wb != j$country_cc, na.rm = TRUE), n_diff)

  # ?world_snapshot states the same mismatch count independently, so the two
  # help pages must agree with each other as well as with the data.
  expect_equal(rd_num(ws_rd, "for [0-9]+ countries"), n_diff)

  # "Three territories have a row but no centroid or area ... Bouvet Island,
  # Gibraltar and the U.S. Minor Outlying Islands."
  no_centroid <- country_meta$iso3c[is.na(country_meta$centroid_lon) |
                                      is.na(country_meta$centroid_lat)]
  expect_setequal(no_centroid, c("BVT", "GIB", "UMI"))
  expect_true(grepl("Three territories have a row",
                    paste(readLines(cm, warn = FALSE), collapse = " "),
                    fixed = TRUE))

  # "plus a curated row for Kosovo (XKX), which countrycode does not carry"
  expect_true("XKX" %in% country_meta$iso3c)
  expect_false("XKX" %in% countrycode::codelist$iso3c)
  expect_true(grepl("curated row for Kosovo",
                    paste(readLines(cm, warn = FALSE), collapse = " "),
                    fixed = TRUE))
  expect_equal(suppressWarnings(convert_country("XKX", origin = "iso3c",
                                                to = "iso3c")), "XKX")
})

test_that("honest-maps.Rmd's claims hold", {
  skip_slow_on_cran()
  # Added for 3.0.0 and, unlike the three older vignettes, never checked. Its
  # island list named the United Kingdom and Indonesia as dropped by contiguity
  # weights when both keep land borders -- a vignette about maps quietly
  # misleading, quietly misleading.
  snap <- countryatlas::world_snapshot$countries

  # "projection_info() says what each of the thirteen preserves"
  expect_equal(nrow(projection_info()), 13L)

  # "Equal-interval and pretty breaks put over 90% of countries into a single
  # class"; "Quantiles put roughly 40 countries in each class"
  mapdf <- suppressWarnings(attach_geometry(snap, geometry = "polygon"))
  tb <- attr(suppressWarnings(classify_compare(mapdf, gdp_per_capita)),
             "countryatlas_classification")
  for (m in c("equal", "pretty")) {
    expect_gt(max(tb$share[tb$method == m]), 0.9)
  }
  expect_true(all(abs(tb$n[tb$method == "quantile"] - 40) <= 2))

  # "silently removes a quarter of the countries with data", and the specific
  # countries named. Contiguity is no longer the default, so it is asked for.
  skip_if_no_sf_geometry()
  r <- suppressWarnings(morans_i(snap, gdp_per_capita, n_perm = 0,
                                 weights = country_weights("contiguity")))
  share_lost <- r$n_excluded / (r$n + r$n_excluded)
  expect_gt(share_lost, 0.2)
  expect_lt(share_lost, 0.3)
  excluded <- r$excluded[[1]]
  expect_true(all(c("JPN", "AUS", "MDG", "NZL", "PHL", "CUB", "LKA", "ISL")
                  %in% excluded))
  # ... and the two the vignette now explains are *not* dropped.
  expect_false(any(c("GBR", "IDN") %in% excluded))
  # "The default is now the five nearest neighbours, so every country with
  # data and a centroid takes part": exactly the ones with no centroid drop.
  k <- morans_i(snap, gdp_per_capita, n_perm = 0)
  expect_identical(k$n + k$n_excluded, r$n + r$n_excluded)
  meta <- countryatlas::country_meta
  no_centroid <- meta$iso3c[is.na(meta$centroid_lon) | is.na(meta$centroid_lat)]
  expect_setequal(k$excluded[[1]],
                  intersect(snap$iso3c[!is.na(snap$gdp_per_capita)], no_centroid))
})

test_that("the vignettes' version and projection lists match the code", {
  # Two lists that drift silently: the ggsql version countryatlas actually
  # enforces, and the projection names sf-and-projections.Rmd enumerates. The
  # vignette said `DRAW spatial` arrived at 0.4.0 while three places in R/ said
  # 0.4.1, which read as a contradiction until the engine and the R package
  # were named separately.
  skip_if_no_source_tree()
  gg <- paste(readLines("../../vignettes/countryatlas-and-ggsql.Rmd",
                        warn = FALSE), collapse = " ")
  src <- paste(readLines("../../R/ggsql.R", warn = FALSE), collapse = " ")
  # The version interactive_map() and as_ggsql_source() actually enforce, and
  # the version the vignette quotes, have to be the same string.
  guard <- countryatlas:::GGSQL_VERSION
  expect_true(grepl(paste0('GGSQL_VERSION <- "', guard, '"'), src, fixed = TRUE))
  expect_true(grepl(guard, gg, fixed = TRUE))

  # sf-and-projections.Rmd enumerates every projection by name. [a-z0-9_], not
  # [a-z_]: "eckert4" has a digit in it.
  sfp <- paste(readLines("../../vignettes/sf-and-projections.Rmd",
                         warn = FALSE), collapse = " ")
  named <- unique(gsub('[`"]', "",
                       regmatches(sfp, gregexpr('`"[a-z0-9_]+"`', sfp))[[1]]))
  expect_length(setdiff(projection_info()$projection, named), 0L)
})

test_that("the get-started vignette's claims hold", {
  skip_slow_on_cran()
  # getting-started.Rmd (merged into countryatlas.Rmd in 5.0.0) said "income
  # is an ordered factor", which it is not -- a plain factor whose levels
  # happen to be in income order, built that way deliberately in data-raw/.
  inc <- countryatlas::world_snapshot$countries$income
  expect_s3_class(inc, "factor")
  expect_false(is.ordered(inc))
  expect_equal(levels(inc)[1], "Not classified")
  expect_equal(levels(inc)[nlevels(inc)], "High income")

  # "search the full World Bank catalogue by name -- offline"
  expect_gt(nrow(wdi_search("renewable energy")), 0L)
  expect_named(wdi_search("renewable energy"), c("indicator", "name"))

  # ?world_snapshot's format section: three elements, sf NULL, and the columns
  # it names by hand.
  w <- countryatlas::world_snapshot
  expect_named(w, c("countries", "sf", "year"))
  expect_null(w$sf)
  expect_true(all(c("iso3c", "iso2c", "country", "gdp_per_capita", "population",
                    "life_expectancy", "co2_per_capita") %in% names(w$countries)))
})

test_that("joining-your-own-data.Rmd's claims hold", {
  skip_slow_on_cran()
  # "snaps such points to the nearest country within tolerance_km (25 km by
  # default)"
  expect_equal(formals(locate_country)$tolerance_km, 25)

  # "West Germany is the instructive case: it resolves to DEU and is *not*
  # flagged -- the Federal Republic never dissolved [...] only the entity that
  # actually ceased to exist is flagged."
  d <- suppressWarnings(dissolve_country(c("West Germany", "East Germany"),
                                         warn = FALSE))
  west <- d[d$input == "West Germany", ]
  east <- d[d$input == "East Germany", ]
  expect_equal(west$iso3c, "DEU")
  expect_true(all(is.na(west$historical)))
  expect_equal(east$iso3c, "DEU")
  expect_true(all(!is.na(east$historical)))
  expect_equal(east$dissolved, 1990L)
  m <- suppressWarnings(check_country_match(c("West Germany", "East Germany")))
  expect_equal(m$historical, c(FALSE, TRUE))
})

test_that("the point-lookup example in the vignettes resolves as printed", {
  skip_slow_on_cran()
  skip_if_no_sf_geometry()
  # locate_country(lon = c(2.35, -74.0, 139.7), lat = c(48.85, 40.7, 35.7))
  loc <- locate_country(lon = c(2.35, -74.0, 139.7),
                        lat = c(48.85, 40.7, 35.7))
  expect_equal(loc$iso3c, c("FRA", "USA", "JPN"))
})

test_that("the row-count and grid-size claims hold", {
  skip_slow_on_cran()
  # articles/full-introduction.Rmd: "not ~98,000 polygon rows"
  n <- nrow(attach_geometry(countryatlas::world_snapshot$countries,
                            geometry = "polygon"))
  expect_gt(n, 90000L)
  expect_lt(n, 110000L)
  # articles/beyond-the-choropleth.Rmd: "the bundled grid covers 247 countries -- see
  # ?world_tiles for the three it omits"
  expect_equal(nrow(countryatlas::world_tiles), 247L)
  expect_equal(nrow(countryatlas::country_meta) -
                 nrow(countryatlas::world_tiles), 3L)
  # beyond-the-choropleth.Rmd names the one country bubble_map()/spike_map()
  # cannot place, Gibraltar. Named in prose, so a centroid-table rebuild must
  # not leave the vignette quietly wrong.
  cent <- world_geometry("centroids", geometry = "polygon")
  snap <- countryatlas::world_snapshot$countries
  lost <- sort(snap$iso3c[!snap$iso3c %in% cent$iso3c &
                            !is.na(snap$population)])
  expect_equal(lost, "GIB")
  # The vignette source is absent from an installed check directory, where
  # these tests run from countryatlas.Rcheck/tests/.
  skip_if_no_source_tree()
  # A website article since 5.0.0, so it is in the source tree only.
  btc_file <- "../../vignettes/articles/beyond-the-choropleth.Rmd"
  skip_if_not(file.exists(btc_file), "article source not present")
  btc <- paste(readLines(btc_file, warn = FALSE), collapse = " ")
  expect_match(btc, "one country with population, Gibraltar", fixed = TRUE)
  expect_match(btc, "covers 247 countries", fixed = TRUE)
})

test_that("the polygon backend keys every feature it can", {
  skip_slow_on_cran()
  # Every region the polygon backend carries resolves to an iso3c, except the
  # three Natural Earth features no ISO code covers, which ?world_geometry
  # names and which are kept so the land is still drawn. A rebuild of the
  # bundled polygons that loses a key shows up here, rather than as silently
  # missing countries on a plot.
  poly <- countryatlas:::get_world_polygons()
  expect_true(all(c("region", "iso3c") %in% names(poly)))
  unresolved <- sort(unique(poly$region[is.na(poly$iso3c)]))
  expect_equal(unresolved, c("Ashmore and Cartier Islands",
                             "Indian Ocean Territories", "Somaliland"))
})

test_that("a custom override changes what the sf backend joins", {
  skip_slow_on_cran()
  # `overrides =` is a documented argument; the sf backend deliberately bypasses
  # its geometry cache for a non-default table, so a custom entry must actually
  # take effect -- and must not leak into a later default call.
  skip_if_no_sf_geometry()
  geom <- world_geometry("countries", geometry = "sf")
  skip_if(!anyNA(geom$iso3c), "sf source has no unresolved feature to override")
  # Natural Earth carries Somaliland with no ISO code; map it onto Somalia.
  custom <- country_overrides(c(Somaliland = "SOM"))
  d <- data.frame(iso3c = "SOM", v = 1)
  with_default <- sum(!is.na(suppressWarnings(
    attach_geometry(d, geometry = "sf"))$v))
  with_custom <- sum(!is.na(suppressWarnings(
    attach_geometry(d, geometry = "sf", overrides = custom))$v))
  expect_gt(with_custom, with_default)
  # Order independence: the cache must not serve the custom result afterwards.
  again <- sum(!is.na(suppressWarnings(
    attach_geometry(d, geometry = "sf"))$v))
  expect_equal(again, with_default)
})

test_that("?attach_geometry's coverage figures match the backends", {
  skip_slow_on_cran()
  # That section tells a reader which countries are missing from the map and
  # what to do about it, so every number in it is a promise. It said Gibraltar,
  # Hong Kong, Macao, Tuvalu and the British Virgin Islands were "in no backend
  # at any scale" -- but the last four are exactly what scale = "medium"
  # rescues, contradicting the sentence before it. (It looks like the no-*tile*
  # list from ?world_tiles, which is the same five names, got copied in.)
  #
  # If this test fails after an rnaturalearthdata update, the help page is what
  # needs changing, not the numbers here.
  skip_if_no_sf_geometry()
  snap <- countryatlas::world_snapshot$countries
  expect_identical(nrow(snap), 216L)

  carried <- function(g) {
    length(intersect(snap$iso3c, g$iso3c[!is.na(g$iso3c)]))
  }
  poly <- world_geometry("countries", geometry = "polygon")
  sf_s <- world_geometry("countries", geometry = "sf", scale = "small")
  sf_m <- world_geometry("countries", geometry = "sf", scale = "medium")
  expect_identical(carried(poly), 215L)
  expect_identical(carried(sf_s), 170L)
  expect_identical(carried(sf_m), 215L)
  # Both 1:50m backends carry the same countries.
  expect_setequal(intersect(snap$iso3c, poly$iso3c),
                  intersect(snap$iso3c, sf_m$iso3c))

  # Gibraltar alone is in none of them.
  absent <- setdiff(snap$iso3c, unique(c(poly$iso3c, sf_s$iso3c, sf_m$iso3c)))
  expect_identical(sort(absent), "GIB")
  # And these four are carried at 1:50m and not at 1:110m.
  for (cc in c("HKG", "MAC", "TUV", "VGB")) {
    expect_true(cc %in% poly$iso3c, info = cc)
    expect_false(cc %in% sf_s$iso3c, info = cc)
    expect_true(cc %in% sf_m$iso3c, info = cc)
  }
})

test_that("the bundled tables are referentially consistent", {
  cm <- countryatlas::country_meta
  wt <- countryatlas::world_tiles
  cg <- countryatlas::country_groups_tbl
  hc <- countryatlas::historical_codes
  ws <- countryatlas::world_snapshot$countries
  valid <- countryatlas:::wdj_known_iso3c()

  # Every code in every table is one the package recognises.
  for (nm in c("country_meta", "world_tiles", "country_groups_tbl",
               "historical_codes", "world_snapshot")) {
    codes <- switch(nm, country_meta = cm$iso3c, world_tiles = wt$iso3c,
                    country_groups_tbl = cg$iso3c, historical_codes = hc$iso3c,
                    world_snapshot = ws$iso3c)
    expect_identical(setdiff(codes, valid), character(0), info = nm)
  }

  # country_meta is the spine: everything else is a subset of it, including
  # the historical successors, now that Kosovo has its curated row.
  expect_identical(setdiff(wt$iso3c, cm$iso3c), character(0))
  expect_identical(setdiff(ws$iso3c, cm$iso3c), character(0))
  expect_identical(setdiff(cg$iso3c, cm$iso3c), character(0))
  expect_identical(setdiff(hc$iso3c, cm$iso3c), character(0))

  # Names agree with country_meta wherever the table is built from it...
  same_names <- function(a, b) {
    j <- merge(a, unique(b), by = "iso3c", suffixes = c("_x", "_y"))
    expect_gt(nrow(j), 100L)
    expect_identical(j$country_x, j$country_y)
  }
  same_names(cm[, c("iso3c", "country")], wt[, c("iso3c", "country")])
  same_names(cm[, c("iso3c", "country")], cg[, c("iso3c", "country")])

  # ...but world_snapshot carries the World Bank's names, which differ for 39 of
  # its 216 countries ("Korea, Rep." vs "South Korea"). Both help pages say so;
  # if this count moves, they need updating.
  j <- merge(cm[, c("iso3c", "country")], ws[, c("iso3c", "country")],
             by = "iso3c", suffixes = c("_meta", "_snap"))
  expect_identical(nrow(j), 216L)
  expect_identical(sum(j$country_meta != j$country_snap), 39L)
  # Every one of the World Bank's names resolves back to its own code, so a
  # frame fetched from the API joins by name: Nauru's is "Naoero" since 2026.
  expect_identical(
    suppressWarnings(countryatlas:::wdj_to_iso3c(ws$country)), ws$iso3c)
  expect_identical(j$country_snap[j$iso3c == "KOR"], "Korea, Rep.")
  expect_identical(j$country_meta[j$iso3c == "KOR"], "South Korea")
})

test_that("no documented indicator code has been retired upstream", {
  skip_slow_on_cran()
  # The World Bank retires series: EN.ATM.CO2E.KT and EN.ATM.CO2E.PC were
  # replaced by the AR5 greenhouse-gas series, and `?country_data`'s example went
  # on quoting the dead one, so anyone copying it got a warning and an all-NA
  # column. R CMD check reports examples "OK" without failing on warnings, so
  # nothing surfaced it. This is a static check -- every indicator code quoted
  # anywhere in the package must be one the bundled table vouches for.
  skip_if_no_source_tree()
  where <- c(list.files("../../R", pattern = "[.]R$", full.names = TRUE),
             list.files("../../man", pattern = "[.]Rd$", full.names = TRUE),
             list.files("../../vignettes", pattern = "[.]Rmd$", full.names = TRUE))
  where <- where[file.exists(where)]
  txt <- unlist(lapply(where, readLines, warn = FALSE))
  quoted <- unique(unlist(regmatches(
    txt, gregexpr('"[A-Z]{2}\\.[A-Z0-9.]{4,}"', txt))))
  quoted <- gsub('"', "", quoted)
  # Five today: the two AR5 CO2 series, NY.GDP.PCAP.KD, SP.DYN.LE00.IN and
  # SP.POP.TOTL. The other fifteen bundled codes live in data-raw/, which does
  # not ship. Assert the sweep found something rather than pinning the count.
  expect_gte(length(quoted), 3L)

  bundled <- countryatlas::common_indicators$code
  expect_identical(setdiff(quoted, bundled), character(0))
})

test_that("group memberships reflect the accessions the table is dated for", {
  # country_groups_tbl is hand-curated and carries an `as_of` stamp, so it can
  # drift silently: the stamp said 2026-06-01 while the lists still had Sweden
  # outside NATO (acceded 7 March 2024), Angola inside OPEC (left 1 January
  # 2024), BRICS at its original five (expanded January 2024 and again in
  # January 2025) and The Gambia outside the Commonwealth (rejoined 2018).
  # These pin the changes so a rebuild cannot quietly revert them.
  g <- countryatlas::country_groups_tbl
  members <- function(grp) sort(g$iso3c[g$group == grp])

  expect_true("SWE" %in% members("NATO"))        # 7 March 2024
  expect_true("FIN" %in% members("NATO"))        # 4 April 2023
  expect_length(members("NATO"), 32L)

  expect_false("AGO" %in% members("OPEC"))       # left 1 January 2024
  expect_false("ARE" %in% members("OPEC"))       # left 1 May 2026
  expect_length(members("OPEC"), 11L)

  # BRICS: the original five plus the 2024 intake and Indonesia (January 2025).
  expect_true(all(c("BRA", "RUS", "IND", "CHN", "ZAF") %in% members("BRICS")))
  expect_true(all(c("EGY", "ETH", "IRN", "ARE", "IDN") %in% members("BRICS")))
  # Saudi Arabia was invited in the same round but never confirmed accession.
  expect_false("SAU" %in% members("BRICS"))

  expect_true("GMB" %in% members("Commonwealth"))  # rejoined 2018
  expect_length(members("Commonwealth"), 56L)

  # The 4.0.0 stamp said 2026-06-01 and still had the UAE in OPEC (it left on
  # 1 May 2026), Bulgaria outside the euro area (it adopted the euro on
  # 1 January 2026) and ASEAN at ten (Timor-Leste joined 26 October 2025).
  expect_true("BGR" %in% members("EuroZone"))
  expect_length(members("EuroZone"), 21L)
  expect_true("TLS" %in% members("ASEAN"))
  expect_length(members("ASEAN"), 11L)

  # The four groups added in 4.0.0, at their current sizes: the African Union
  # without the Sahrawi Republic, which has no ISO code; ECOWAS after Burkina
  # Faso, Mali and Niger left (29 January 2025); CARICOM's full members; the
  # Pacific Islands Forum's eighteen.
  expect_length(members("AU"), 54L)
  expect_true("MAR" %in% members("AU"))          # rejoined 2017
  expect_length(members("ECOWAS"), 12L)
  expect_false(any(c("BFA", "MLI", "NER") %in% members("ECOWAS")))
  expect_length(members("CARICOM"), 15L)
  expect_length(members("PIF"), 18L)

  # Unchanged reference points, so a bad rebuild shows up as more than a shift.
  expect_length(members("EU"), 27L)               # post-Brexit
  expect_length(members("OECD"), 38L)             # Costa Rica joined 2021
  expect_length(members("G7"), 7L)
  expect_length(members("G20"), 19L)              # plus the EU and the AU
  expect_false("GBR" %in% members("EU"))
  expect_identical(attr(g, "as_of"), "2026-11-01")
})

test_that("historical_codes distinguishes succession from continuation", {
  hc <- countryatlas::historical_codes
  expect_true("relation" %in% names(hc))
  expect_setequal(unique(hc$relation), c("succession", "continuation"))
  # A code listed among its own successors continued by construction.
  self <- !is.na(hc$iso3c_hist) & hc$iso3c_hist == hc$iso3c
  expect_true(all(hc$relation[self] == "continuation"))
  # The cases the audit used to get wrong, pinned by name.
  rel <- function(hist, iso) hc$relation[hc$historical == hist & hc$iso3c == iso]
  expect_equal(rel("North Yemen", "YEM"), "continuation")
  expect_equal(rel("Sudan (former)", "SDN"), "continuation")
  expect_equal(rel("Sudan (former)", "SSD"), "succession")
  expect_equal(rel("South Vietnam", "VNM"), "continuation")
  expect_equal(rel("East Germany", "DEU"), "continuation")
  expect_equal(rel("United Arab Republic", "EGY"), "continuation")
  expect_equal(rel("Czechoslovakia", "CZE"), "succession")
  expect_equal(rel("Soviet Union", "ARM"), "succession")
})

test_that("audit_time_coverage does not flag states that still exist", {
  skip_slow_on_cran()
  # `historical_codes` conflates succession with continuation, and reading every
  # row as the first made this verb report Yemen, Sudan and Vietnam as dissolved
  # and Germany and Egypt as not yet existing -- Sudan in both directions at
  # once. On a world_data(1960:2020) panel that was about a hundred false rows,
  # printed by default, from the verb whose job is catching that mistake.
  live <- data.frame(
    iso3c = c("YEM", "SDN", "VNM", "DEU", "EGY", "SDN"),
    year = c(2020L, 2020L, 2020L, 1985L, 1960L, 2000L),
    value = 1:6, stringsAsFactors = FALSE)
  expect_equal(nrow(audit_time_coverage(live)), 0L)

  # The genuine cases must still be caught, in both directions.
  real <- data.frame(
    iso3c = c("SSD", "CZE", "ARM", "CUW", "SUN", "YUG"),
    year = c(2005L, 1990L, 1985L, 2005L, 1995L, 1995L),
    value = 1:6, stringsAsFactors = FALSE)
  out <- audit_time_coverage(real)
  expect_equal(nrow(out), 6L)
  expect_setequal(out$issue[out$iso3c %in% c("SSD", "CZE", "ARM", "CUW")],
                  "before_existence")
  expect_setequal(out$issue[out$iso3c %in% c("SUN", "YUG")], "after_dissolution")
})

test_that("the data-raw override snapshot still matches the package's table", {
  skip_slow_on_cran()
  # data-raw/overrides_snapshot.R carries a second copy of the override table
  # with a "Keep in sync" comment and nothing enforcing it. They are identical
  # today; this is what keeps them that way, since a divergence would mean the
  # bundled datasets were built with different country resolution from the one
  # the package uses at runtime.
  skip_if_no_source_tree()
  env <- new.env()
  sys.source("../../data-raw/overrides_snapshot.R", envir = env)
  expect_identical(env$wdj_overrides_snapshot(), countryatlas:::build_overrides())
})

test_that("countryatlas.Rmd shows what it says", {
  skip_slow_on_cran()
  # The get-started vignette's join and lookups, as printed there.
  left <- data.frame(country = c("Czechia", "South Korea", "Viet Nam"),
                     gdp = c(28, 33, 4))
  right <- data.frame(nation = c("Czech Republic", "Korea, Rep.", "Vietnam"),
                      pop = c(10.9, 51.7, 100.3))
  expect_silent(j <- country_join(left, right, country, nation))
  expect_identical(j$iso3c, c("CZE", "KOR", "VNM"))
  expect_false(anyNA(j$pop))
  cl <- classify_countries(data.frame(iso3c = "VNM", year = c(2026, 2027)),
                           "income")
  expect_identical(as.character(cl$income),
                   c("Lower middle income", "Upper middle income"))
})
