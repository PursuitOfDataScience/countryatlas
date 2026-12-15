# Package index

## Core data assembly

One call to a map-ready table, the light analysis table, and bare
geometry.

- [`world_data()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_data.md)
  **\[stable\]** : Map-ready, enriched country tibble
- [`country_data()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_data.md)
  **\[stable\]** : Lightweight one-row-per-country table
- [`world_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_geometry.md)
  **\[stable\]** : Geometry without the data
- [`locate_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/locate_country.md)
  **\[stable\]** : Tag coordinates with the country that contains them
- [`country_borders()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_borders.md)
  **\[stable\]** : Country adjacency (shared land borders)
- [`neighbors()`](https://pursuitofdatascience.github.io/countryatlas/reference/neighbors.md)
  **\[stable\]** : A country's neighbours
- [`distance_between()`](https://pursuitofdatascience.github.io/countryatlas/reference/distance_between.md)
  **\[stable\]** : Great-circle distance between two countries

## Data sources beyond the World Bank

One verb, many providers. A registry rather than more Suggests, so a
source with no CRAN package is still first class – and a way to find out
where two providers disagree.

- [`register_country_source()`](https://pursuitofdatascience.github.io/countryatlas/reference/register_country_source.md)
  **\[stable\]** : Register a data source on the country spine
- [`remove_country_source()`](https://pursuitofdatascience.github.io/countryatlas/reference/remove_country_source.md)
  **\[stable\]** : Remove a registered data source
- [`country_sources()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_sources.md)
  **\[stable\]** : The registered data sources
- [`fetch_indicator()`](https://pursuitofdatascience.github.io/countryatlas/reference/fetch_indicator.md)
  **\[stable\]** : Fetch an indicator from any registered source
- [`add_indicator()`](https://pursuitofdatascience.github.io/countryatlas/reference/add_indicator.md)
  **\[stable\]** : Fetch an indicator and join it to your data
- [`compare_sources()`](https://pursuitofdatascience.github.io/countryatlas/reference/compare_sources.md)
  **\[stable\]** : Do two sources agree?
- [`fetch_owid()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_adapters.md)
  [`fetch_eurostat()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_adapters.md)
  [`fetch_oecd()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_adapters.md)
  [`fetch_comtrade()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_adapters.md)
  : Built-in source adapters
- [`fetch_sdmx()`](https://pursuitofdatascience.github.io/countryatlas/reference/fetch_sdmx.md)
  **\[stable\]** : Read any SDMX statistics service
- [`source_info()`](https://pursuitofdatascience.github.io/countryatlas/reference/source_info.md)
  [`` `source_info<-`() ``](https://pursuitofdatascience.github.io/countryatlas/reference/source_info.md)
  **\[stable\]** : Where the numbers came from
- [`wdi_vintages()`](https://pursuitofdatascience.github.io/countryatlas/reference/wdi_vintages.md)
  **\[stable\]** : The World Development Indicators releases the archive
  holds
- [`compare_vintages()`](https://pursuitofdatascience.github.io/countryatlas/reference/compare_vintages.md)
  **\[stable\]** : How much did a World Bank series change between
  releases?
- [`clear_country_cache()`](https://pursuitofdatascience.github.io/countryatlas/reference/clear_country_cache.md)
  **\[stable\]** : Clear the cached downloads

## Time

Historical borders, dated group membership, existence spans, and a check
that a panel respects when countries actually existed.

- [`historical_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/historical_geometry.md)
  **\[stable\]** : Historical country boundaries
- [`country_timeline()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_timeline.md)
  **\[stable\]** : A country's existence span, predecessors and
  successors
- [`audit_time_coverage()`](https://pursuitofdatascience.github.io/countryatlas/reference/audit_time_coverage.md)
  **\[stable\]** : Does the data respect when countries existed?

## The join engine

The package’s mission, exposed for your own data.

- [`standardize_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/standardize_country.md)
  **\[stable\]** : Add ISO codes and classifications to any data frame
- [`join_world()`](https://pursuitofdatascience.github.io/countryatlas/reference/join_world.md)
  **\[stable\]** : One call: your data, on a map
- [`attach_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/attach_geometry.md)
  **\[stable\]** : Attach geometry to a country-level table
- [`country_join()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_join.md)
  **\[stable\]** : Reconcile and join two messy country tables
- [`country_join_all()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_join_all.md)
  **\[stable\]** : Join many messy country tables on the ISO spine
- [`dissolve_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/dissolve_country.md)
  **\[stable\]** : Resolve dissolved entities to their successor states

## Diagnostics & data quality

Never lose a country silently.

- [`check_country_match()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_country_match.md)
  **\[stable\]** : Pre-flight country-match report
- [`repair_country_names()`](https://pursuitofdatascience.github.io/countryatlas/reference/repair_country_names.md)
  **\[stable\]** : Auto-repair country names to their closest known
  match
- [`country_overrides()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_overrides.md)
  **\[stable\]** : Curated country-name overrides (replaces the silent
  drop-list)
- [`audit_coverage()`](https://pursuitofdatascience.github.io/countryatlas/reference/audit_coverage.md)
  **\[stable\]** : Coverage / missingness audit

## Reference data & code translation

- [`convert_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/convert_country.md)
  **\[stable\]** : Friendly country-code conversion
- [`country_codes()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_codes.md)
  **\[stable\]** : The countrycode codelist as a tidy tibble
- [`country_groups()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_groups.md)
  **\[stable\]** : Country-group membership
- [`in_group()`](https://pursuitofdatascience.github.io/countryatlas/reference/in_group.md)
  **\[stable\]** : Is a country in a group?
- [`classify_countries()`](https://pursuitofdatascience.github.io/countryatlas/reference/classify_countries.md)
  **\[stable\]** : Classify countries as they were classified at the
  time
- [`update_classifications()`](https://pursuitofdatascience.github.io/countryatlas/reference/update_classifications.md)
  **\[experimental\]** : Fetch the current World Bank classification
- [`wdi_search()`](https://pursuitofdatascience.github.io/countryatlas/reference/wdi_search.md)
  **\[stable\]** : Search World Bank indicators

## Analysis helpers

- [`per_capita()`](https://pursuitofdatascience.github.io/countryatlas/reference/per_capita.md)
  **\[stable\]** : Normalise an indicator by population
- [`rate_check()`](https://pursuitofdatascience.github.io/countryatlas/reference/rate_check.md)
  **\[stable\]** : Flag rates computed over tiny denominators
- [`smooth_rates()`](https://pursuitofdatascience.github.io/countryatlas/reference/smooth_rates.md)
  **\[stable\]** : Shrink unreliable rates toward the global rate
- [`rate_funnel()`](https://pursuitofdatascience.github.io/countryatlas/reference/rate_funnel.md)
  **\[experimental\]** : A funnel plot for rates
- [`deflate()`](https://pursuitofdatascience.github.io/countryatlas/reference/deflate.md)
  **\[stable\]** : Convert a money series to constant prices
- [`to_ppp()`](https://pursuitofdatascience.github.io/countryatlas/reference/to_ppp.md)
  **\[stable\]** : Convert to purchasing-power-parity terms
- [`interpolate_missing()`](https://pursuitofdatascience.github.io/countryatlas/reference/interpolate_missing.md)
  **\[stable\]** : Fill missing values, and say that you did
- [`convergence_club()`](https://pursuitofdatascience.github.io/countryatlas/reference/convergence_club.md)
  **\[stable\]** : Convergence clubs
- [`aggregate_regions()`](https://pursuitofdatascience.github.io/countryatlas/reference/aggregate_regions.md)
  **\[stable\]** : Roll countries up to region / income / continent
- [`aggregate_groups()`](https://pursuitofdatascience.github.io/countryatlas/reference/aggregate_groups.md)
  **\[stable\]** : Aggregate by dated group membership
- [`rank_countries()`](https://pursuitofdatascience.github.io/countryatlas/reference/rank_countries.md)
  **\[stable\]** : Add rank, percentile and z-score
- [`complete_years()`](https://pursuitofdatascience.github.io/countryatlas/reference/complete_years.md)
  **\[stable\]** : Fill or interpolate panel gaps
- [`growth_rate()`](https://pursuitofdatascience.github.io/countryatlas/reference/growth_rate.md)
  **\[stable\]** : Year-on-year (or compound) growth rate
- [`index_to()`](https://pursuitofdatascience.github.io/countryatlas/reference/index_to.md)
  **\[stable\]** : Rebase a series to an index (base year = 100)
- [`share_of_world()`](https://pursuitofdatascience.github.io/countryatlas/reference/share_of_world.md)
  **\[stable\]** : Each country's share of the world total
- [`lag_by_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/lag_by_country.md)
  [`diff_by_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/lag_by_country.md)
  **\[stable\]** : Panel lag / difference by country
- [`correlate_indicators()`](https://pursuitofdatascience.github.io/countryatlas/reference/correlate_indicators.md)
  **\[stable\]** : Pairwise correlation of indicators on the spine
- [`beta_convergence()`](https://pursuitofdatascience.github.io/countryatlas/reference/beta_convergence.md)
  **\[stable\]** : Beta convergence (growth regression)
- [`sigma_convergence()`](https://pursuitofdatascience.github.io/countryatlas/reference/sigma_convergence.md)
  **\[stable\]** : Sigma convergence (dispersion over time)
- [`gini()`](https://pursuitofdatascience.github.io/countryatlas/reference/gini.md)
  **\[stable\]** : Gini coefficient (population-weightable)
- [`theil()`](https://pursuitofdatascience.github.io/countryatlas/reference/theil.md)
  **\[stable\]** : Theil index, with between/within decomposition
- [`inequality()`](https://pursuitofdatascience.github.io/countryatlas/reference/inequality.md)
  **\[stable\]** : Inequality, every standard measure at once
- [`transition_matrix()`](https://pursuitofdatascience.github.io/countryatlas/reference/transition_matrix.md)
  **\[stable\]** : Markov transitions between income classes
- [`spatial_markov()`](https://pursuitofdatascience.github.io/countryatlas/reference/spatial_markov.md)
  **\[experimental\]** : Markov transitions conditioned on the
  neighbours
- [`rank_mobility()`](https://pursuitofdatascience.github.io/countryatlas/reference/rank_mobility.md)
  **\[experimental\]** : How much did the ranking change?

## Spatial statistics

Weights first, statistics second. country_weights() is the piece that
lets an island participate at all – and lets adjacency be something
other than geography.

- [`country_weights()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_weights.md)
  **\[stable\]** : Spatial weights on the country spine
- [`morans_i()`](https://pursuitofdatascience.github.io/countryatlas/reference/morans_i.md)
  **\[stable\]** : Global Moran's I (spatial autocorrelation)
- [`eb_morans_i()`](https://pursuitofdatascience.github.io/countryatlas/reference/eb_morans_i.md)
  **\[stable\]** : Moran's I for rates, not fooled by small denominators
- [`local_morans()`](https://pursuitofdatascience.github.io/countryatlas/reference/local_morans.md)
  **\[stable\]** : Local Moran's I (LISA)
- [`bivariate_lisa()`](https://pursuitofdatascience.github.io/countryatlas/reference/bivariate_lisa.md)
  **\[stable\]** : Bivariate local Moran: high X among high Y
- [`lisa_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/lisa_map.md)
  **\[stable\]** : Map LISA clusters
- [`gearys_c()`](https://pursuitofdatascience.github.io/countryatlas/reference/gearys_c.md)
  **\[stable\]** : Geary's C (spatial autocorrelation)
- [`getis_ord()`](https://pursuitofdatascience.github.io/countryatlas/reference/getis_ord.md)
  **\[stable\]** : Getis-Ord G statistics (hot spots)
- [`spatial_lag()`](https://pursuitofdatascience.github.io/countryatlas/reference/spatial_lag.md)
  **\[stable\]** : The neighbour average, as a column
- [`join_counts()`](https://pursuitofdatascience.github.io/countryatlas/reference/join_counts.md)
  **\[stable\]** : Join counts: do neighbours share a category?

## Visualization

A full vocabulary of projected, area-honest maps.

- [`world_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_map.md)
  **\[stable\]** : One-line choropleth, several honest styles
- [`globe_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/globe_map.md)
  **\[stable\]** : Orthographic globe choropleth
- [`spin_globe()`](https://pursuitofdatascience.github.io/countryatlas/reference/spin_globe.md)
  **\[stable\]** : Spin the globe
- [`facet_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/facet_map.md)
  **\[stable\]** : Small-multiple choropleths
- [`bubble_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/bubble_map.md)
  **\[stable\]** : Proportional-symbol (bubble) map
- [`spike_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/spike_map.md)
  **\[stable\]** : Spike map (heights at country centroids)
- [`bivariate_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/bivariate_map.md)
  **\[stable\]** : Two-variable bivariate choropleth
- [`ternary_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/ternary_map.md)
  **\[experimental\]** : Ternary choropleth for three-part compositions
- [`cartogram_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/cartogram_map.md)
  **\[stable\]** : Area-honest cartogram
- [`dorling_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/dorling_map.md)
  **\[stable\]** : Dorling cartogram (first-class verb)
- [`tile_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/tile_map.md)
  **\[stable\]** : Equal-area world tile grid
- [`tile_trend_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/tile_trend_map.md)
  **\[experimental\]** : A small line chart for every country, on the
  tile grid
- [`flow_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/flow_map.md)
  **\[stable\]** : Great-circle origin-destination flow map
- [`animate_world()`](https://pursuitofdatascience.github.io/countryatlas/reference/animate_world.md)
  **\[stable\]** : Animate a choropleth over time
- [`interactive_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/interactive_map.md)
  **\[stable\]** : Web-ready interactive choropleth
- [`world_map_ui()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_map_ui.md)
  [`world_map_server()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_map_ui.md)
  **\[experimental\]** : A Shiny module that draws a world map
- [`value_by_alpha_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/value_by_alpha_map.md)
  **\[stable\]** : Value-by-alpha: equalise a rate by its denominator
- [`gridded_cartogram()`](https://pursuitofdatascience.github.io/countryatlas/reference/gridded_cartogram.md)
  **\[stable\]** : One square per N people
- [`geom_country_labels()`](https://pursuitofdatascience.github.io/countryatlas/reference/geom_country_labels.md)
  **\[stable\]** : Centroid-anchored country labels
- [`theme_world_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/theme_world_map.md)
  **\[stable\]** : A clean theme for world maps
- [`zoom_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/zoom_map.md)
  **\[stable\]** : Zoom a map without losing its projection
- [`project_lonlat()`](https://pursuitofdatascience.github.io/countryatlas/reference/project_lonlat.md)
  **\[stable\]** : Project longitude and latitude onto a countryatlas
  map
- [`simplify_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/simplify_geometry.md)
  **\[stable\]** : Simplify (thin) geometry for faster plotting

## Honest maps

Say which classification you chose and what it did, show where the data
is not, and make projection distortion visible rather than asserted.

- [`classify_compare()`](https://pursuitofdatascience.github.io/countryatlas/reference/classify_compare.md)
  **\[stable\]** : The same map under several classifications
- [`coverage_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/coverage_map.md)
  **\[stable\]** : Map the data availability itself
- [`projection_info()`](https://pursuitofdatascience.github.io/countryatlas/reference/projection_info.md)
  **\[stable\]** : What a projection preserves
- [`projection_compare()`](https://pursuitofdatascience.github.io/countryatlas/reference/projection_compare.md)
  **\[stable\]** : The same map under several projections
- [`projection_distortion()`](https://pursuitofdatascience.github.io/countryatlas/reference/projection_distortion.md)
  **\[stable\]** : Measure what a projection distorts
- [`tissot_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/tissot_map.md)
  **\[stable\]** : Tissot's indicatrix: what a projection does to the
  ground
- [`cartogram_diagnostics()`](https://pursuitofdatascience.github.io/countryatlas/reference/cartogram_diagnostics.md)
  **\[stable\]** : Did the cartogram actually converge?
- [`map_provenance()`](https://pursuitofdatascience.github.io/countryatlas/reference/map_provenance.md)
  **\[stable\]** : What went into this map
- [`map_alt_text()`](https://pursuitofdatascience.github.io/countryatlas/reference/map_alt_text.md)
  **\[experimental\]** : Describe a map in words, for alt text
- [`map_citation()`](https://pursuitofdatascience.github.io/countryatlas/reference/map_citation.md)
  **\[stable\]** : Cite exactly what a map used
- [`check_palette()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_palette.md)
  **\[stable\]** : Check a map's colours under colour-vision deficiency
- [`dispute_policy()`](https://pursuitofdatascience.github.io/countryatlas/reference/dispute_policy.md)
  **\[stable\]** : State which map convention you are using
- [`check_dispute_coverage()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_dispute_coverage.md)
  **\[stable\]** : Which disputed territories does your data touch?

## Flows and networks

Bilateral data on the ISO spine.

- [`flow_matrix()`](https://pursuitofdatascience.github.io/countryatlas/reference/flow_matrix.md)
  **\[stable\]** : An origin-destination table as a matrix
- [`country_network()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_network.md)
  **\[stable\]** : Describe an origin-destination table as a network
- [`od_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/od_map.md)
  **\[stable\]** : Origin-destination small multiples

## Reporting

For the audience that wanted a table.

- [`country_factsheet()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_factsheet.md)
  **\[stable\]** : Everything the package knows about one country
- [`world_table()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_table.md)
  **\[stable\]** : A publication-ready table from a map-ready frame

## Subnational

Below the country level, scoped to where a maintained code system and
free geometry both exist.

- [`standardize_subnational()`](https://pursuitofdatascience.github.io/countryatlas/reference/standardize_subnational.md)
  **\[stable\]** : Standardise subnational region names to ISO 3166-2
- [`nuts_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/nuts_geometry.md)
  **\[stable\]** : NUTS geometry for Europe
- [`subnational_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/subnational_map.md)
  **\[stable\]** : Map subnational data

## Database rendering (ggsql)

Hand curated tables to ggsql for database-side spatial rendering.

- [`as_ggsql_source()`](https://pursuitofdatascience.github.io/countryatlas/reference/as_ggsql_source.md)
  **\[stable\]** : Export a countryatlas table as a ggsql source
- [`world_query()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_query.md)
  **\[stable\]** : Emit a ggsql spatial query for a country map

## Defunct

Errors that name the replacement, until removal in 6.0.0.

- [`clear_wdi_cache()`](https://pursuitofdatascience.github.io/countryatlas/reference/clear_wdi_cache.md)
  **\[defunct\]** : Clear the World Bank cache (defunct)

## Bundled datasets

- [`world_snapshot`](https://pursuitofdatascience.github.io/countryatlas/reference/world_snapshot.md)
  : Offline snapshot of world data
- [`country_meta`](https://pursuitofdatascience.github.io/countryatlas/reference/country_meta.md)
  : Static per-country metadata
- [`common_indicators`](https://pursuitofdatascience.github.io/countryatlas/reference/common_indicators.md)
  : Curated indicator catalogue
- [`country_groups_tbl`](https://pursuitofdatascience.github.io/countryatlas/reference/country_groups_tbl.md)
  : Country-group membership (point-in-time)
- [`world_tiles`](https://pursuitofdatascience.github.io/countryatlas/reference/world_tiles.md)
  : Equal-area world tile-grid layout
- [`historical_codes`](https://pursuitofdatascience.github.io/countryatlas/reference/historical_codes.md)
  : Historical / dissolved entities and their successor states
- [`country_groups_history`](https://pursuitofdatascience.github.io/countryatlas/reference/country_groups_history.md)
  : Dated country-group membership
- [`country_classifications`](https://pursuitofdatascience.github.io/countryatlas/reference/country_classifications.md)
  : Dated World Bank classifications
- [`disputed_territories`](https://pursuitofdatascience.github.io/countryatlas/reference/disputed_territories.md)
  : Disputed territories

## Package

- [`countryatlas`](https://pursuitofdatascience.github.io/countryatlas/reference/countryatlas-package.md)
  [`countryatlas-package`](https://pursuitofdatascience.github.io/countryatlas/reference/countryatlas-package.md)
  : countryatlas: join World Bank data, country codes and maps on the
  ISO spine
