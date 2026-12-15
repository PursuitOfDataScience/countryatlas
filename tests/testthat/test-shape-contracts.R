# Shape contracts (T4 of the 5.0.0 plan). Every export that takes a frame
# declares what it does with each input shape in helper-shapes.R: the shapes
# that found 5.0.0's silent wrong answers after every per-verb argument check
# had passed. An outcome is "ok" (no warning, no classed message, no error)
# unless `expect` names it, so a new verb cannot ship without answering each
# shape, and a verb that starts to answer one differently fails here.

geo <- function(d) suppressWarnings(attach_geometry(d))

shape_contracts <- list(
  add_indicator = list(
    time = "cs",
    fn = function(d) {
      add_indicator(d[, setdiff(names(d), "u")], "shape_src", "u")
    },
    expect = c(key_types = "error:countryatlas_column_type")),
  aggregate_groups = list(
    time = "panel",
    fn = function(d) aggregate_groups(d, v, "EU", min_coverage = 0),
    expect = c(key_types = "error:countryatlas_column_type",
               dup = "warning:countryatlas_duplicate_rows")),
  aggregate_regions = list(
    time = "cs",
    fn = function(d) aggregate_regions(d, v, min_coverage = 0),
    expect = c(panel = "message:countryatlas_by_year",
               dup = "warning:countryatlas_duplicate_rows",
               nonfinite = "warning:countryatlas_infinite_value")),
  animate_world = list(
    time = "panel",
    needs = "gganimate",
    fn = function(d) animate_world(geo(d), v),
    expect = c(transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  as_ggsql_source = list(
    time = "cs",
    fn = function(d) as_ggsql_source(d, format = "frame"),
    expect = c()),
  attach_geometry = list(
    time = "cs",
    fn = function(d) attach_geometry(d),
    expect = c()),
  audit_coverage = list(
    time = "cs",
    fn = function(d) audit_coverage(d, "v"),
    expect = c(panel = "warning:countryatlas_panel")),
  audit_time_coverage = list(
    time = "panel",
    fn = function(d) audit_time_coverage(d, quiet = TRUE),
    expect = c()),
  beta_convergence = list(
    time = "panel",
    fn = function(d) beta_convergence(d, v),
    expect = c(panel = "error:countryatlas_error",
               key_types = "error:countryatlas_column_type",
               dup = "warning:countryatlas_duplicate_rows")),
  bivariate_lisa = list(
    time = "cs",
    fn = function(d) bivariate_lisa(d, v, u, n_perm = 99),
    expect = c(panel = "warning:countryatlas_panel")),
  bivariate_map = list(
    time = "cs",
    needs = c("sf", "biscale"),
    fn = function(d) bivariate_map(attach_geometry(d, geometry = "sf"), v, u),
    expect = c(panel = "warning:countryatlas_panel",
               ties = "error:countryatlas_not_classifiable",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  bubble_map = list(
    time = "cs",
    fn = function(d) bubble_map(geo(d), v),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_unusable_size")),
  cartogram_map = list(
    time = "cs",
    needs = c("sf", "cartogram"),
    fn = function(d) {
      cartogram_map(attach_geometry(d, geometry = "sf"), w, type = "dorling",
                    fill = v)
    },
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_unusable_weight")),
  check_dispute_coverage = list(
    time = "cs",
    fn = function(d) check_dispute_coverage(d, quiet = TRUE),
    expect = c()),
  classify_compare = list(
    time = "cs",
    fn = function(d) {
      classify_compare(geo(d), v, methods = c("quantile", "equal"))
    },
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified")),
  classify_countries = list(
    time = "cs",
    fn = function(d) classify_countries(d[, c("iso3c", "year", "v")], "income"),
    expect = c(key_types = "error:countryatlas_column_type")),
  complete_years = list(
    time = "panel",
    fn = function(d) complete_years(d, value = "v"),
    expect = c(key_types = "error:countryatlas_column_type",
               dup = "warning:countryatlas_duplicate_rows")),
  convergence_club = list(
    time = "panel",
    fn = function(d) convergence_club(d, v),
    expect = c(base = "warning:countryatlas_low_power",
               panel = "warning:countryatlas_low_power",
               ties = "warning:countryatlas_low_power",
               transformed = "warning:countryatlas_low_power",
               key_types = "warning:countryatlas_low_power",
               dup = "error:countryatlas_duplicate_rows",
               nonfinite = paste0("warning:countryatlas_incomplete_series+",
                                  "warning:countryatlas_low_power"))),
  correlate_indicators = list(
    time = "cs",
    fn = function(d) correlate_indicators(d, v, u),
    expect = c(panel = "warning:countryatlas_panel")),
  country_join = list(
    time = "cs",
    fn = function(d) {
      country_join(shape_base()[, c("iso3c", "year", "u")],
                   d[, c("iso3c", "year", "v")], iso3c, iso3c,
                   origin_x = "iso3c", origin_y = "iso3c")
    },
    expect = c(base = "message:countryatlas_join_year",
               panel = "message:countryatlas_join_year",
               ties = "message:countryatlas_join_year",
               transformed = "message:countryatlas_join_year",
               key_types = paste0("message:countryatlas_join_year+",
                                  "message:countryatlas_key_coerced"),
               dup = paste0("message:countryatlas_join_year+",
                            "warning:countryatlas_row_multiplication"),
               nonfinite = "message:countryatlas_join_year")),
  country_join_all = list(
    time = "cs",
    fn = function(d) {
      country_join_all(list(shape_base()[, c("iso3c", "year", "u")],
                            d[, c("iso3c", "year", "v")]),
                       by = "iso3c", origin = "iso3c")
    },
    expect = c(base = "message:countryatlas_join_year",
               panel = "message:countryatlas_join_year",
               ties = "message:countryatlas_join_year",
               transformed = "message:countryatlas_join_year",
               key_types = paste0("message:countryatlas_join_year+",
                                  "message:countryatlas_key_coerced"),
               dup = paste0("message:countryatlas_join_year+",
                            "warning:countryatlas_row_multiplication"),
               nonfinite = "message:countryatlas_join_year")),
  country_network = list(
    time = "flow",
    fn = function(d) country_network(d, from, to, weight = w),
    expect = c(nonfinite = "warning:countryatlas_flow_dropped")),
  coverage_map = list(
    time = "cs",
    fn = function(d) coverage_map(geo(d), v),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified")),
  deflate = list(
    time = "panel",
    fn = function(d) deflate(d, v, 2020, deflator = u),
    expect = c(key_types = "error:countryatlas_column_type",
               dup = "warning:countryatlas_duplicate_rows")),
  diff_by_country = list(
    time = "panel",
    fn = function(d) diff_by_country(d, v),
    expect = c(panel = "warning:countryatlas_all_na_result",
               dup = "warning:countryatlas_duplicate_rows")),
  dorling_map = list(
    time = "cs",
    needs = c("sf", "cartogram"),
    fn = function(d) {
      dorling_map(attach_geometry(d, geometry = "sf"), w, fill = v)
    },
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_unusable_weight")),
  eb_morans_i = list(
    time = "cs",
    col = "num",
    fn = function(d) eb_morans_i(d, num, den, n_perm = 99),
    expect = c(panel = "warning:countryatlas_panel")),
  facet_map = list(
    time = "panel",
    fn = function(d) facet_map(geo(d), v, year),
    expect = c(transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  flow_map = list(
    time = "flow",
    fn = function(d) flow_map(d, from, to, weight = w),
    expect = c(nonfinite = "warning:countryatlas_flow_dropped")),
  flow_matrix = list(
    time = "flow",
    fn = function(d) flow_matrix(d, from, to, weight = w),
    expect = c(nonfinite = "warning:countryatlas_flow_dropped")),
  gearys_c = list(
    time = "cs",
    fn = function(d) gearys_c(d, v, n_perm = 99),
    expect = c(panel = "warning:countryatlas_panel")),
  getis_ord = list(
    time = "cs",
    fn = function(d) getis_ord(d, v),
    expect = c(panel = "warning:countryatlas_panel")),
  globe_map = list(
    time = "cs",
    needs = "mapproj",
    fn = function(d) globe_map(geo(d), v, geometry = "polygon"),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  gridded_cartogram = list(
    time = "cs",
    fn = function(d) gridded_cartogram(d, w, cells = 300, fill = v),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified")),
  growth_rate = list(
    time = "panel",
    fn = function(d) growth_rate(d, v),
    expect = c(panel = "warning:countryatlas_all_na_result",
               dup = "warning:countryatlas_duplicate_rows",
               nonfinite = "warning:countryatlas_infinite_base")),
  index_to = list(
    time = "panel",
    fn = function(d) index_to(d, v, 2019),
    expect = c(panel = "warning:countryatlas_no_base_year",
               dup = "warning:countryatlas_duplicate_rows",
               nonfinite = "warning:countryatlas_no_base_year")),
  interactive_map = list(
    time = "cs",
    needs = "plotly",
    fn = function(d) interactive_map(geo(d), v),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  interpolate_missing = list(
    time = "panel",
    fn = function(d) interpolate_missing(d, "v"),
    expect = c(dup = "warning:countryatlas_duplicate_rows")),
  join_counts = list(
    time = "cs",
    fn = function(d) {
      d$v <- factor(ifelse(d$v > 5000, "high", "low"))
      join_counts(d, v, n_perm = 99)
    },
    expect = c(panel = "warning:countryatlas_panel")),
  join_world = list(
    time = "cs",
    fn = function(d) {
      join_world(d[, setdiff(names(d), c("iso3c", "region"))], country)
    },
    expect = c()),
  lag_by_country = list(
    time = "panel",
    fn = function(d) lag_by_country(d, v),
    expect = c(panel = "warning:countryatlas_all_na_result",
               dup = "warning:countryatlas_duplicate_rows")),
  lisa_map = list(
    time = "cs",
    fn = function(d) lisa_map(geo(d), v, n_perm = 99),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified")),
  local_morans = list(
    time = "cs",
    fn = function(d) local_morans(d, v, n_perm = 99),
    expect = c(panel = "warning:countryatlas_panel")),
  morans_i = list(
    time = "cs",
    fn = function(d) morans_i(d, v, n_perm = 99),
    expect = c(panel = "warning:countryatlas_panel")),
  od_map = list(
    time = "flow",
    fn = function(d) od_map(d, from, to, weight = w),
    expect = c(nonfinite = "warning:countryatlas_flow_dropped")),
  per_capita = list(
    time = "cs",
    fn = function(d) per_capita(d, v, w),
    expect = c()),
  projection_compare = list(
    time = "cs",
    needs = "sf",
    fn = function(d) {
      projection_compare(attach_geometry(d, geometry = "sf"), v,
                         projections = c("equal_earth", "robinson"))
    },
    expect = c(panel = "warning:countryatlas_panel",
               nonfinite = "warning:countryatlas_infinite_fill")),
  rank_countries = list(
    time = "cs",
    fn = function(d) rank_countries(d, v),
    expect = c(panel = "warning:countryatlas_panel",
               dup = "warning:countryatlas_duplicate_rows",
               nonfinite = "warning:countryatlas_undefined_index")),
  rank_mobility = list(
    time = "panel",
    fn = function(d) rank_mobility(d, v, 2019, 2020),
    expect = c(panel = "error:countryatlas_error",
               dup = "error:countryatlas_duplicate_rows")),
  rate_check = list(
    time = "cs",
    col = "num",
    fn = function(d) rate_check(d, num, den),
    expect = c(panel = "warning:countryatlas_panel")),
  rate_funnel = list(
    time = "cs",
    col = "num",
    fn = function(d) rate_funnel(d, num, den),
    expect = c(panel = "warning:countryatlas_panel",
               nonfinite = "warning:countryatlas_unusable_rows")),
  share_of_world = list(
    time = "cs",
    fn = function(d) share_of_world(d, v),
    expect = c(dup = "warning:countryatlas_duplicate_rows",
               nonfinite = "warning:countryatlas_no_rates")),
  sigma_convergence = list(
    time = "panel",
    fn = function(d) sigma_convergence(d, v),
    expect = c(dup = "warning:countryatlas_duplicate_rows")),
  smooth_rates = list(
    time = "cs",
    col = "num",
    fn = function(d) smooth_rates(d, num, den),
    expect = c()),
  spatial_lag = list(
    time = "cs",
    fn = function(d) spatial_lag(d, v),
    expect = c()),
  spatial_markov = list(
    time = "panel",
    fn = function(d) spatial_markov(d, v, n_classes = 3),
    expect = c(panel = "warning:countryatlas_no_transitions",
               ties = "message:countryatlas_tied_classes",
               dup = "error:countryatlas_duplicate_rows")),
  spike_map = list(
    time = "cs",
    fn = function(d) spike_map(geo(d), v),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_unusable_size")),
  spin_globe = list(
    time = "cs",
    needs = c("gifski", "mapproj"),
    fn = function(d) {
      spin_globe(d, v, n_frames = 2, width = 120, height = 120,
                 file = tempfile(fileext = ".gif"))
    },
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  standardize_country = list(
    time = "cs",
    fn = function(d) {
      standardize_country(d[, setdiff(names(d), "iso3c")], country, add = "iso3c")
    },
    expect = c()),
  standardize_subnational = list(
    na = "keyed on subnational region names,
    not on country rows"),
  subnational_map = list(
    na = "draws NUTS regions,
    whose geometry needs giscoR and the network"),
  ternary_map = list(
    time = "cs",
    col = "a",
    fn = function(d) ternary_map(geo(d), a, b, c),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  tile_map = list(
    time = "cs",
    fn = function(d) tile_map(d, v),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  tile_trend_map = list(
    time = "panel",
    fn = function(d) tile_trend_map(d, v),
    expect = c(transformed = "message:countryatlas_source_modified",
               key_types = "error:countryatlas_column_type",
               dup = "error:countryatlas_duplicate_rows")),
  to_ppp = list(
    time = "cs",
    fn = function(d) to_ppp(d, v, factor = u),
    expect = c(dup = "warning:countryatlas_duplicate_rows")),
  transition_matrix = list(
    time = "panel",
    fn = function(d) transition_matrix(d, v, n_classes = 3),
    expect = c(panel = "warning:countryatlas_no_transitions",
               ties = "message:countryatlas_tied_classes",
               dup = "error:countryatlas_duplicate_rows")),
  value_by_alpha_map = list(
    time = "cs",
    fn = function(d) value_by_alpha_map(geo(d), v, w),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  world_map = list(
    time = "cs",
    fn = function(d) world_map(geo(d), v),
    expect = c(panel = "warning:countryatlas_panel",
               transformed = "message:countryatlas_source_modified",
               nonfinite = "warning:countryatlas_infinite_fill")),
  world_table = list(
    time = "cs",
    fn = function(d) world_table(d, v, engine = "tibble"),
    expect = c(panel = "warning:countryatlas_panel"))
)

# The map verbs build a plot for every shape, so they run as their own test.
SHAPE_MAP_VERBS <- c("animate_world",
  "bivariate_map",
  "bubble_map",
  "cartogram_map",
  "classify_compare",
  "coverage_map",
  "dorling_map",
  "facet_map",
  "flow_map",
  "globe_map",
  "gridded_cartogram",
  "interactive_map",
  "lisa_map",
  "od_map",
  "projection_compare",
  "spike_map",
  "spin_globe",
  "ternary_map",
  "tile_map",
  "tile_trend_map",
  "value_by_alpha_map",
  "world_map")

run_shape_contracts <- function(verbs) {
  rlang::local_options(rlib_message_verbosity = "verbose",
                       rlib_warning_verbosity = "verbose")
  register_country_source("shape_src", cache = FALSE,
    fetch = function(indicator, countries = NULL, years = NULL) {
      out <- shape_base()[, c("iso3c", "year", "u")]
      names(out)[3] <- indicator
      out
    })
  withr::defer(remove_country_source("shape_src"))
  for (nm in verbs) {
    k <- shape_contracts[[nm]]
    if (!is.null(k$na)) next
    if (!all(vapply(k$needs, requireNamespace, NA, quietly = TRUE))) next
    for (s in c("base", SHAPES)) {
      want <- if (s %in% names(k$expect)) k$expect[[s]] else "ok"
      got <- shape_signature(k$fn, shape_frame(s, k$time, k$col %||% "v"))
      expect_identical(got, want, label = sprintf("%s on the %s shape", nm, s))
    }
  }
}

test_that("every export that takes a frame answers every shape", {
  skip_slow_on_cran()
  ns <- asNamespace("countryatlas")
  ex <- getNamespaceExports("countryatlas")
  takes_frame <- ex[vapply(ex, function(f) {
    o <- get(f, ns)
    is.function(o) && identical(names(formals(o))[1L], "data")
  }, NA)]
  expect_setequal(names(shape_contracts),
                  c(takes_frame, "country_join", "country_join_all"))
  for (nm in names(shape_contracts)) {
    k <- shape_contracts[[nm]]
    if (!is.null(k$na)) {
      expect_true(is.character(k$na) && nzchar(k$na), label = nm)
      next
    }
    expect_true(is.function(k$fn), label = nm)
    expect_true(k$time %in% c("cs", "panel", "flow"), label = nm)
    expect_true(all(names(k$expect) %in% c("base", SHAPES)), label = nm)
  }
  expect_true(all(SHAPE_MAP_VERBS %in% names(shape_contracts)))
})

test_that("data verbs answer every input shape as declared", {
  skip_slow_on_cran()
  run_shape_contracts(setdiff(names(shape_contracts), SHAPE_MAP_VERBS))
})

test_that("map verbs answer every input shape as declared", {
  skip_slow_on_cran()
  # Without sf the polygon backend projects through the package's own Equal
  # Earth; the contracts are written for the full stack.
  skip_if_not_installed("sf")
  run_shape_contracts(SHAPE_MAP_VERBS)
})
