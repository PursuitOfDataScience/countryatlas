## Submission

This is a major release, 5.0.0, five weeks after 4.0.0 (published on
2026-11-08). It is a consolidation release: no new map type, statistical
family or data provider, and one new export, `update_classifications()`.

* **It fixes the WARNING on three macOS flavours.** r-release-macos-x86_64,
  r-oldrel-macos-arm64 and r-oldrel-macos-x86_64 reported "Missing or
  unexported object: 'ggsql::ggsql_widget'": those flavours cannot install
  ggsql 0.5.2 and checked against 0.3.3. Every ggsql function is now looked up
  with `getExportedValue()` when it is called, after the version gate, so no
  `ggsql::` reference remains in `R/` (a test enforces it).
* **sf is waiting on it.** r-spatial/sf#2616 makes `rbind()` keep attributes,
  which broke `projection_compare()` in 4.0.0; this release fixes that, and
  the sf maintainer will merge the change once a countryatlas release carrying
  the fix is on CRAN.

## Breaking changes

Every one is listed in `NEWS.md` with the argument that restores the old
behaviour. In brief:

* `aggregate_regions()` aggregates a panel by year (a message says so) rather
  than adding the years together.
* The provider adapters refuse a response with two different values for one
  country-year instead of keeping an arbitrary row.
* A weighted aggregate with members of unknown weight reports its weighted
  coverage as `NA` and falls back to the count; way back `min_coverage = 0`.
* `transition_matrix()` and `spatial_markov()` class values by rank, tied
  values at their average rank.
* A source record whose column has changed is reported as modified; the
  legend falls back to the column name.
* `country_join()` warns when a join repeats rows; way back
  `relationship = "one-to-many"`.
* The coverage line of a map of World Bank data counts the economies the
  World Bank covers, and the other territories apart.

## Removed and renamed

* Defunct, each erroring with its replacement named, and to be removed in
  6.0.0: `clear_wdi_cache()`, `geometry = "maps"`, `convert_country(from)`,
  `classify_compare(n)`, `flow_map(n)`, `repair_country_names(verbose)` and
  `morans_i(scale)`. All were deprecated in 4.0.0, whose NEWS announced their
  removal in this release.
* Renamed: `backend` is `geometry` in `bubble_map()`, `globe_map()` and
  `spin_globe()`; `backend` still works, with a deprecation warning.

## Dependencies

* Imports are unchanged.
* Removed from Suggests: `covr` (the coverage workflow installs it itself),
  `maps` (with the defunct `geometry = "maps"`), `stringdist` (name
  suggestions use base R's `utils::adist()`) and `magick` (`spin_globe()`
  writes its GIF with `gifski`). 38 Suggests where there were 42.
* `update_classifications()` reads the World Bank's API only when called; it
  is never run by an example, a test or a vignette, and it writes only to the
  package cache in `tools::R_user_dir("countryatlas", "cache")` (under
  `tempdir()` whenever `_R_CHECK_PACKAGE_NAME_` is set).

## R CMD check results

`R CMD check --as-cran --run-donttest` of the 5.0.0 tarball on R 4.4.1, with
every Suggest that installs there (ggsql needs R >= 4.5), gives 0 errors and
nothing from the package. The rest is the maintainer's machine:

* WARNING, `qpdf` is not installed.
* NOTEs, "unable to verify current time" and no `tidy` for the HTML manual.
* NOTE, new files in other directories: `~/.cache/fontconfig` only, which the
  system fontconfig library creates the first time R's cairo PNG device draws
  (while the vignettes are rebuilt). It appears because the check ran with an
  empty `HOME` so that any stray write would show; the package writes nothing
  outside `tempdir()`.

GitHub Actions passes on macOS, Windows and Linux (R devel, release and
oldrel), and on a depends-only configuration with every Suggest absent. The
whole test suite also passes against the current CRAN releases of ggplot2
(4.0.5), S7 (1.0.1), testthat (3.3.2) and the other dependencies.

## Check time

4.0.0's slowest flavour, r-oldrel-macos-x86_64, took 692 s, 244 s of them
rebuilding vignettes and 165 s running tests. In paired, interleaved runs on
one machine (11 pairs), the vignettes now build in 0.55 times the CPU (95% CI
0.54 to 0.62) and the tests CRAN runs take 0.66 times (0.62 to 0.71); 32 more
slow tests have skipped on CRAN since. That projects to under 530 s on that
flavour. The source tarball is 2.6 MB (3.4 MB for 4.0.0) and installs at
4.4 MB, below the 5 MB at which the size note appears.

## Reverse dependencies

There are none.

## The marked-UTF-8 strings note

On older R (4.1.x) the check reports a note about marked UTF-8 strings. They
are intentional and correctly marked: the flag emoji in `country_meta$flag`
and accented country names in the bundled datasets. Every name in the curated
override table is plain ASCII, so name matching does not depend on the
locale.
