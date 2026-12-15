# The annual data refresh

The World Bank publishes each fiscal year's income groups, regions and lending
categories on 1 July. From then until a release carries them, the monthly
`data-dry-run` workflow fails its "Is the bundled classification current?"
step, and users can fetch the new year with `update_classifications()`.

Each July:

1. **Classifications.** Run `Rscript data-raw/country_classifications.R`. It
   reads OGHIST and CLASS for the new fiscal year, validates eight known
   countries against the live API and sets `vintage` and `valid_through`
   (the last day of the new fiscal year). Read the diff of
   `data/country_classifications.rda` through `classify_countries()`.
2. **Snapshot.** Run `Rscript data-raw/build_datasets.R`. It keeps the
   snapshot year by the coverage rule written at its top (move a year only
   when the next one is as well covered) and records the WDI release.
3. **Groups.** Re-verify every group in `data-raw/country_groups_history.R`
   against official sources (accessions, exits, suspensions; the 4.0.0
   completion pass found three stale memberships nobody had listed), update
   the spells, set `GROUPS_VERIFIED_ON` to the date of the check, and run the
   script.
4. **Tests.** The clock tests in `tests/testthat/test-update-classifications.R`
   name the fiscal year the bundled table ends with; move them on a year.
5. **Release.** A data release is the owner's decision. Until one ships,
   `update_classifications()` serves the new fiscal year from the cache.
