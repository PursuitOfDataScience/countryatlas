# countryatlas: join World Bank data, country codes and maps on the ISO spine

`countryatlas` exists to kill one recurring source of pain: country
names never line up across data sources. The package makes ISO codes the
universal join key and hands you a ready-to-map tibble that stitches
together map geometry (bundled Natural Earth polygons, or Natural Earth
`sf`), World Bank indicators
([`WDI::WDI()`](https://rdrr.io/pkg/WDI/man/WDI.html)) and the
[`countrycode::countrycode()`](https://rdrr.io/pkg/countrycode/man/countrycode.html)
crosswalk.

## Details

The happy path stays one call:
[`world_data()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_data.md).
Everything else is opt-in.

## Core data assembly

[`world_data()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_data.md),
[`country_data()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_data.md),
[`world_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_geometry.md),
[`locate_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/locate_country.md),
[`country_borders()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_borders.md),
[`neighbors()`](https://pursuitofdatascience.github.io/countryatlas/reference/neighbors.md),
[`distance_between()`](https://pursuitofdatascience.github.io/countryatlas/reference/distance_between.md).

## Data sources beyond the World Bank

[`fetch_indicator()`](https://pursuitofdatascience.github.io/countryatlas/reference/fetch_indicator.md),
[`add_indicator()`](https://pursuitofdatascience.github.io/countryatlas/reference/add_indicator.md),
[`compare_sources()`](https://pursuitofdatascience.github.io/countryatlas/reference/compare_sources.md),
[`country_sources()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_sources.md),
[`register_country_source()`](https://pursuitofdatascience.github.io/countryatlas/reference/register_country_source.md),
[`remove_country_source()`](https://pursuitofdatascience.github.io/countryatlas/reference/remove_country_source.md),
and the adapters
[`fetch_owid()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_adapters.md),
[`fetch_eurostat()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_adapters.md),
[`fetch_oecd()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_adapters.md)
and
[`fetch_comtrade()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_adapters.md).

## The join engine

[`standardize_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/standardize_country.md),
[`join_world()`](https://pursuitofdatascience.github.io/countryatlas/reference/join_world.md),
[`attach_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/attach_geometry.md),
[`country_join()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_join.md),
[`country_join_all()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_join_all.md),
[`dissolve_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/dissolve_country.md).

## Diagnostics

[`check_country_match()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_country_match.md),
[`repair_country_names()`](https://pursuitofdatascience.github.io/countryatlas/reference/repair_country_names.md),
[`country_overrides()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_overrides.md),
[`audit_coverage()`](https://pursuitofdatascience.github.io/countryatlas/reference/audit_coverage.md).

## Reference data

[`convert_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/convert_country.md),
[`country_codes()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_codes.md),
[`country_groups()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_groups.md),
[`in_group()`](https://pursuitofdatascience.github.io/countryatlas/reference/in_group.md),
[`wdi_search()`](https://pursuitofdatascience.github.io/countryatlas/reference/wdi_search.md),
and the datasets
[country_meta](https://pursuitofdatascience.github.io/countryatlas/reference/country_meta.md),
[common_indicators](https://pursuitofdatascience.github.io/countryatlas/reference/common_indicators.md),
[country_groups_tbl](https://pursuitofdatascience.github.io/countryatlas/reference/country_groups_tbl.md),
[country_groups_history](https://pursuitofdatascience.github.io/countryatlas/reference/country_groups_history.md),
[world_snapshot](https://pursuitofdatascience.github.io/countryatlas/reference/world_snapshot.md),
[world_tiles](https://pursuitofdatascience.github.io/countryatlas/reference/world_tiles.md),
[historical_codes](https://pursuitofdatascience.github.io/countryatlas/reference/historical_codes.md),
[disputed_territories](https://pursuitofdatascience.github.io/countryatlas/reference/disputed_territories.md).

## Time

[`country_timeline()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_timeline.md),
[`audit_time_coverage()`](https://pursuitofdatascience.github.io/countryatlas/reference/audit_time_coverage.md),
[`historical_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/historical_geometry.md).

## Analysis helpers

[`per_capita()`](https://pursuitofdatascience.github.io/countryatlas/reference/per_capita.md),
[`aggregate_regions()`](https://pursuitofdatascience.github.io/countryatlas/reference/aggregate_regions.md),
[`rank_countries()`](https://pursuitofdatascience.github.io/countryatlas/reference/rank_countries.md),
[`complete_years()`](https://pursuitofdatascience.github.io/countryatlas/reference/complete_years.md),
[`interpolate_missing()`](https://pursuitofdatascience.github.io/countryatlas/reference/interpolate_missing.md),
[`growth_rate()`](https://pursuitofdatascience.github.io/countryatlas/reference/growth_rate.md),
[`index_to()`](https://pursuitofdatascience.github.io/countryatlas/reference/index_to.md),
[`share_of_world()`](https://pursuitofdatascience.github.io/countryatlas/reference/share_of_world.md),
[`lag_by_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/lag_by_country.md),
[`diff_by_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/lag_by_country.md),
[`deflate()`](https://pursuitofdatascience.github.io/countryatlas/reference/deflate.md),
[`to_ppp()`](https://pursuitofdatascience.github.io/countryatlas/reference/to_ppp.md),
[`rate_check()`](https://pursuitofdatascience.github.io/countryatlas/reference/rate_check.md),
[`smooth_rates()`](https://pursuitofdatascience.github.io/countryatlas/reference/smooth_rates.md),
[`correlate_indicators()`](https://pursuitofdatascience.github.io/countryatlas/reference/correlate_indicators.md),
[`beta_convergence()`](https://pursuitofdatascience.github.io/countryatlas/reference/beta_convergence.md),
[`sigma_convergence()`](https://pursuitofdatascience.github.io/countryatlas/reference/sigma_convergence.md),
[`convergence_club()`](https://pursuitofdatascience.github.io/countryatlas/reference/convergence_club.md),
[`gini()`](https://pursuitofdatascience.github.io/countryatlas/reference/gini.md),
[`theil()`](https://pursuitofdatascience.github.io/countryatlas/reference/theil.md).

## Spatial statistics and networks

[`country_weights()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_weights.md),
[`morans_i()`](https://pursuitofdatascience.github.io/countryatlas/reference/morans_i.md),
[`local_morans()`](https://pursuitofdatascience.github.io/countryatlas/reference/local_morans.md),
[`lisa_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/lisa_map.md),
[`gearys_c()`](https://pursuitofdatascience.github.io/countryatlas/reference/gearys_c.md),
[`getis_ord()`](https://pursuitofdatascience.github.io/countryatlas/reference/getis_ord.md),
[`spatial_lag()`](https://pursuitofdatascience.github.io/countryatlas/reference/spatial_lag.md);
[`flow_matrix()`](https://pursuitofdatascience.github.io/countryatlas/reference/flow_matrix.md),
[`country_network()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_network.md),
[`od_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/od_map.md).

## Visualization

[`world_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_map.md),
[`globe_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/globe_map.md),
[`spin_globe()`](https://pursuitofdatascience.github.io/countryatlas/reference/spin_globe.md),
[`facet_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/facet_map.md),
[`bubble_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/bubble_map.md),
[`spike_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/spike_map.md),
[`bivariate_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/bivariate_map.md),
[`cartogram_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/cartogram_map.md),
[`dorling_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/dorling_map.md),
[`gridded_cartogram()`](https://pursuitofdatascience.github.io/countryatlas/reference/gridded_cartogram.md),
[`tile_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/tile_map.md),
[`flow_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/flow_map.md),
[`animate_world()`](https://pursuitofdatascience.github.io/countryatlas/reference/animate_world.md),
[`interactive_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/interactive_map.md),
[`geom_country_labels()`](https://pursuitofdatascience.github.io/countryatlas/reference/geom_country_labels.md),
[`theme_world_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/theme_world_map.md),
[`simplify_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/simplify_geometry.md).

## Honest maps

[`classify_compare()`](https://pursuitofdatascience.github.io/countryatlas/reference/classify_compare.md),
[`coverage_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/coverage_map.md),
[`value_by_alpha_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/value_by_alpha_map.md),
[`projection_info()`](https://pursuitofdatascience.github.io/countryatlas/reference/projection_info.md),
[`projection_compare()`](https://pursuitofdatascience.github.io/countryatlas/reference/projection_compare.md),
[`projection_distortion()`](https://pursuitofdatascience.github.io/countryatlas/reference/projection_distortion.md),
[`tissot_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/tissot_map.md),
[`cartogram_diagnostics()`](https://pursuitofdatascience.github.io/countryatlas/reference/cartogram_diagnostics.md),
[`map_provenance()`](https://pursuitofdatascience.github.io/countryatlas/reference/map_provenance.md),
[`dispute_policy()`](https://pursuitofdatascience.github.io/countryatlas/reference/dispute_policy.md),
[`check_dispute_coverage()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_dispute_coverage.md).

## Subnational

[`standardize_subnational()`](https://pursuitofdatascience.github.io/countryatlas/reference/standardize_subnational.md),
[`nuts_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/nuts_geometry.md),
[`subnational_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/subnational_map.md).

## Reporting

[`country_factsheet()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_factsheet.md),
[`world_table()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_table.md).

## Database rendering (ggsql)

[`as_ggsql_source()`](https://pursuitofdatascience.github.io/countryatlas/reference/as_ggsql_source.md),
[`world_query()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_query.md).

## Performance & caching

[`clear_country_cache()`](https://pursuitofdatascience.github.io/countryatlas/reference/clear_country_cache.md),
[`update_classifications()`](https://pursuitofdatascience.github.io/countryatlas/reference/update_classifications.md).

## Lifecycle

Every exported function's help page carries its stage.

- Stable:

  The interface changes only in a major release (6.0.0), and then with a
  deprecation first and a way back named in NEWS.

- Experimental:

  New, with an interface still being learned from use: it may change in
  a minor release, with a NEWS entry. In 5.0.0 these are
  [`ternary_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/ternary_map.md),
  [`tile_trend_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/tile_trend_map.md),
  [`spatial_markov()`](https://pursuitofdatascience.github.io/countryatlas/reference/spatial_markov.md),
  [`rank_mobility()`](https://pursuitofdatascience.github.io/countryatlas/reference/rank_mobility.md),
  [`rate_funnel()`](https://pursuitofdatascience.github.io/countryatlas/reference/rate_funnel.md),
  [`world_map_ui()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_map_ui.md),
  [`world_map_server()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_map_ui.md),
  [`map_alt_text()`](https://pursuitofdatascience.github.io/countryatlas/reference/map_alt_text.md)
  and
  [`update_classifications()`](https://pursuitofdatascience.github.io/countryatlas/reference/update_classifications.md).

- Deprecated:

  Still works, with a warning naming the replacement, until the next
  major release.

- Defunct:

  Errors, naming the replacement; removed in the next major release.

## Options

Eight options change the package's behaviour. All are unset by default.

- `countryatlas.cache_dir`:

  Where the persistent cache lives, one directory per source. Defaults
  to `tools::R_user_dir("countryatlas", "cache")`; set it to `""` for
  session-only caching. See
  [`clear_country_cache()`](https://pursuitofdatascience.github.io/countryatlas/reference/clear_country_cache.md).

- `countryatlas.cache_max_age`:

  How long a persistent cache entry stays usable, in seconds. Defaults
  to 30 days. World Bank figures are revised, so an old entry is not
  merely stale on disk – it is a different answer from the one the API
  would give now. A single non-negative number; `Inf` for no expiry.

- `countryatlas.cache_max_size`:

  The size cap on the persistent cache, in bytes. Defaults to 50 MB,
  past which the least-recently-used entries are dropped. CRAN policy
  allows a package cache under
  [`tools::R_user_dir()`](https://rdrr.io/r/tools/userdir.html) only if
  its contents are actively managed. A single non-negative number; `Inf`
  for no cap.

- `countryatlas.workers`:

  How many processes fetch indicators in parallel (only when the cache
  is on disk – a memory-only memo cannot survive a fork). Defaults to
  one fewer than the available cores, and to 2 under `R CMD check`, per
  CRAN policy. Must be a single finite number; values below one are
  clamped to one.

- `countryatlas.timeout`:

  How long one request to a provider may take, in seconds. Defaults
  to 60. Every built-in source goes through the same client, so a
  failing fetch is bounded: at most `countryatlas.retries + 1` requests
  of this length each, plus the waits between them.

- `countryatlas.retries`:

  How many times a request is retried after a failure worth retrying
  (HTTP 429, a 5xx, a dropped connection), with exponential backoff and
  jitter, honouring `Retry-After`. Defaults to 3; a whole number from 0
  to 10.

- `countryatlas.strict`:

  Set to `TRUE` to make a failed download an error (class
  `countryatlas_fetch_failed`) instead of a warning and an empty result,
  for a pipeline that must not continue with data missing. The default,
  `FALSE`, is what CRAN asks of a package that uses the network: fail
  gracefully.

- `countryatlas.dispute_policy`:

  Which map convention disputed territories are drawn under: `"none"`
  (default), `"de_facto"`, `"de_jure"` or `"neutral"`. Set it with
  [`dispute_policy()`](https://pursuitofdatascience.github.io/countryatlas/reference/dispute_policy.md)
  rather than directly, which also reports what the setting does and
  does not change.

- `countryatlas.worldview`:

  A Natural Earth point of view the `sf` backend draws, as the viewing
  country's ISO code (`"IND"`) or `"ISO"`; unset by default. Set it with
  `dispute_policy(worldview = )`, which validates it; see
  [`world_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_geometry.md).

## See also

Useful links:

- <https://pursuitofdatascience.github.io/countryatlas/>

- <https://github.com/PursuitOfDataScience/countryatlas>

- Report bugs at
  <https://github.com/PursuitOfDataScience/countryatlas/issues>

## Author

**Maintainer**: Youzhi Yu <yuyouzhi666@icloud.com>
