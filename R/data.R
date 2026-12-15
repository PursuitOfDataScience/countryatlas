# Bundled datasets --------------------------------------------------------------

#' Offline snapshot of world data
#'
#' A small, lazy-loaded, one-row-per-country snapshot of a curated indicator
#' set for one recent year. It lets every example, test and vignette run
#' offline and deterministically, without the World Bank API.
#'
#' @format A list with three elements:
#' \describe{
#'   \item{countries}{A tibble, one row per country, with `iso3c`, `iso2c`,
#'     `country`, the classifications `continent`, `region` and `income`, and
#'     the curated indicators `gdp_per_capita`, `population`,
#'     `life_expectancy` and `co2_per_capita`.}
#'   \item{sf}{`NULL` in the released package -- geometry is not bundled twice.
#'     Attach it on demand with [attach_geometry()]:
#'     `attach_geometry(world_snapshot$countries, geometry = "sf")` pulls the
#'     same Natural Earth 110m polygons from `rnaturalearth`.}
#'   \item{year}{The reference year.}
#' }
#'   `country` carries the World Bank's own names, which differ from the
#'   `countrycode` names used by [country_meta] for 39 countries.
#'
#'   `income` and `region` are the World Bank's classifications in force on
#'   1 January of the snapshot year (fiscal year 2024), from
#'   [country_classifications]: the regions are therefore the ones before the
#'   July 2025 change, with Afghanistan and Pakistan in South Asia. Data
#'   fetched with [world_data()] carries the current fiscal year's instead, and
#'   [source_info()] says which each frame holds.
#'
#'   The `"provenance"` attribute records the World Development Indicators
#'   release the values come from, the build date, the package versions used,
#'   and why the snapshot is on its year: it moves to a newer year only when
#'   every indicator's coverage there is within five percentage points of the
#'   current year's. The indicator columns carry a [source_info()] record.
#'   The `"valid_through"` attribute is the date of that release
#'   (2026-07-13): a later release may revise the values.
#' @source World Bank World Development Indicators, release 2026-07 (CC BY
#'   4.0), and the World Bank's classifications. Snapshot year: 2024.
"world_snapshot"

#' Static per-country metadata
#'
#' One row per country with the facts people constantly need and currently
#' scrape together by hand.
#'
#' @format A tibble with one row per country and columns `iso3c`, `iso2c`,
#'   `country`, `continent`, `region`, `un_region`, `income`, `capital`,
#'   `capital_lat`, `capital_lon`, `centroid_lat`, `centroid_lon`, `area_km2`,
#'   `currency`, `tld`, `landlocked`, `flag`.
#'
#'   Assembled from [countrycode::codelist], plus a curated row for Kosovo
#'   (`XKX`), which `countrycode` does not carry, so [distance_between()] and
#'   the k-nearest-neighbour weights can use it. Centroids and areas come
#'   from the bundled Natural Earth 1:50m polygons, the ones the polygon
#'   backend draws, with each country's holes taken out; territories drawn as
#'   part of their country (French Guiana, Svalbard) take theirs from Natural
#'   Earth's map units. Three territories have a row but no centroid or area,
#'   because Natural Earth does not draw them at 1:50m: Bouvet Island,
#'   Gibraltar and the U.S. Minor Outlying Islands.
#'
#'   `income` and `region` are the World Bank's for the current fiscal year
#'   (the `"classification"` attribute names it, `"FY2027"`), from
#'   [country_classifications], so they agree with what [world_data()]
#'   returns; `region` falls back to `countrycode`'s where the World Bank
#'   lists no region.
#'
#'   `country` therefore carries the English names from `countrycode`
#'   ("South Korea", "Congo - Kinshasa"), which differ from the World Bank's for
#'   39 of the 216 countries in [world_snapshot] ("Korea, Rep.",
#'   "Congo, Dem. Rep."). Each
#'   table is faithful to its own source, so join on `iso3c` and keep whichever
#'   label you want to display -- reconciling the two is what [country_join()]
#'   is for.
#' @source Assembled from \pkg{countrycode}, \pkg{WDI} metadata (capitals),
#'   the World Bank's classifications and Natural Earth geometry.
"country_meta"

#' Curated indicator catalogue
#'
#' A friendly-name to WDI-code lookup so `indicator = common_indicators$population`
#' beats memorising `"SP.POP.TOTL"`.
#'
#' @format A tibble with columns `name` (friendly name), `code` (WDI indicator
#'   code) and `description`.
#' @source World Bank indicator catalogue.
"common_indicators"

#' Country-group membership (point-in-time)
#'
#' A curated, dated membership table for the common country groups.
#'
#' @format A tibble with columns `group`, `iso3c`, `country`.
#' @section The groups:
#' Twenty-six groups: `"EU"`, `"EuroZone"`, `"NATO"`, `"OECD"`, `"G7"`,
#' `"G20"`, `"BRICS"`, `"ASEAN"`, `"EFTA"`, `"Commonwealth"`, `"OPEC"`,
#' `"Mercosur"`, `"GCC"`, `"Nordic"`, `"Visegrad"`, `"SCO"`, `"CPTPP"`,
#' `"RCEP"`, `"EAC"`, `"SADC"`, `"APEC"`, `"ArabLeague"`, and since 4.0.0 the
#' African Union (`"AU"`), `"ECOWAS"`, `"CARICOM"` (full members) and the
#' Pacific Islands Forum (`"PIF"`). Only countries and territories with an ISO
#' 3166-1 code are listed: the G20's European Union and African Union members
#' are not, and neither is the African Union's Sahrawi Arab Democratic
#' Republic, which has no code of its own. A suspended member is a member
#' here; [country_groups_history] records the suspensions it can date.
#' @section As of when:
#' Membership is a snapshot taken on **2026-11-01**, carried on the table
#' itself:
#'
#' ```r
#' attr(country_groups_tbl, "as_of")
#' #> [1] "2026-11-01"
#' ```
#'
#' Read the attribute rather than this paragraph if you need the date in code;
#' it is set from a single constant in `data-raw/build_datasets.R`, so it
#' cannot drift from the data the way a hand-written date can. For membership
#' at any other date use [country_groups_history] and
#' [country_groups(as_of = )][country_groups()], which is the table this
#' snapshot is a slice of.
#'
#' @source Curated from official membership lists, as of the date above. (This
#'   used to point at the package `NEWS` for the reference date, where two
#'   different dates were on record -- an Rd should not delegate a fact to a
#'   changelog.)
"country_groups_tbl"

#' Equal-area world tile-grid layout
#'
#' A statebins-style equal-area tile layout: one square per country, positioned
#' on a `row`/`col` grid derived from country centroids. Used by [tile_map()].
#'
#' The grid holds one row for each of the 247 countries in [country_meta] that
#' has a bundled centroid; the 3 without one (`BVT`, `GIB`, `UMI` -- see
#' [country_meta]) have no tile and so cannot be drawn by [tile_map()].
#'
#' @format A tibble with columns `iso3c`, `country`, `row`, `col`; one row per
#'   country, with `row`/`col` unique across the grid.
#' @source Derived from Natural Earth country centroids.
"world_tiles"

#' Historical / dissolved entities and their successor states
#'
#' A curated crosswalk from dissolved entities (Soviet Union, Yugoslavia,
#' Czechoslovakia, ...) to the modern states that succeeded them -- one row per
#' (entity, successor) pair, dated, so historical panels can be brought onto
#' the modern ISO spine honestly instead of being silently dropped (or worse:
#' `countrycode` resolves `"USSR"` to Russia alone). Consumed by
#' [dissolve_country()] and flagged by [check_country_match()].
#'
#' Kosovo (`XKX`) is included among the Yugoslavia and Serbia-and-Montenegro
#' successors on a *territory* basis (its territory was part of both); filter
#' it out if your analysis follows strict UN-membership succession.
#'
#' @format A tibble with one row per (entity, successor):
#' \describe{
#'   \item{historical}{Canonical name of the dissolved entity.}
#'   \item{iso3c_hist}{The alpha-3 code the entity held at dissolution, where
#'     one existed (`SUN`, `YUG`, `CSK`, `DDR`, `ANT`, `SCG`, `YMD`, ...); it
#'     may since have been inherited by a successor (e.g. `YEM`).}
#'   \item{dissolved}{Year the entity ceased to exist.}
#'   \item{iso3c, country}{The successor state.}
#'   \item{relation}{How the successor relates to the entity, per successor:
#'     `"succession"` if it is a genuinely new state created at `dissolved`, or
#'     `"continuation"` if the same state carried on (possibly with less
#'     territory) or a state that already existed absorbed the entity. Sudan is
#'     both at once -- `SDN` continued and `SSD` is new -- which is why the
#'     relation is per successor rather than per entity. The distinction
#'     matters: a `"continuation"` was *not* created at `dissolved`, so testing
#'     its data against that year says nothing, and the code did not cease to
#'     exist either. [audit_time_coverage()] keys on this column for both
#'     reasons.}
#' }
#' @source Curated from ISO 3166-3 and the historical record.
"historical_codes"

#' Dated country-group membership
#'
#' When each country joined -- and where applicable left, or was suspended
#' from -- each of twenty international groups. The dated counterpart to
#' [country_groups_tbl], which is a single current snapshot.
#'
#' A snapshot silently misstates any panel that spans an accession: an EU panel
#' over 2015-2020 either includes the United Kingdom throughout or excludes it
#' throughout, and both are wrong. [country_groups()] and [in_group()] read this
#' table when given `as_of`.
#'
#' @format A tibble with `r nrow(countryatlas::country_groups_history)` rows:
#' \describe{
#'   \item{group}{Group name.}
#'   \item{iso3c}{ISO 3166-1 alpha-3 code.}
#'   \item{country}{Country name.}
#'   \item{from}{Date the spell took effect.}
#'   \item{to}{The first date on which it no longer held (it runs up to the
#'     day before), or `NA` for one still in force. The United Kingdom's EU
#'     `to` is therefore 2020-02-01: it left at the end of 31 January 2020.}
#'   \item{status}{`"member"` or `"suspended"`. A country can have several
#'     spells in a group: Seychelles left SADC in 2004 and rejoined in 2008,
#'     and Syria was suspended from the Arab League from 2011 to 2023.
#'     [country_groups()] and [in_group()] count the member spells only.}
#' }
#'
#' @section Scope, and what is deliberately absent:
#' Twenty groups are dated: EU, EuroZone, NATO, OECD, ASEAN, EFTA, GCC,
#' Mercosur, Nordic, Visegrad, BRICS, G7, and since 4.0.0 G20 (its nineteen
#' member countries), SCO, CPTPP, RCEP, EAC, SADC, APEC (member economies, so
#' Hong Kong and Taiwan too) and the Arab League (`"ArabLeague"`). Every date
#' carries its source in `data-raw/country_groups_history.R`. **Six groups are
#' not dated**, and that is a decision rather than an omission, made again for
#' each of them in 4.0.0: the Commonwealth's own record of its suspensions
#' gives months only and the other sources differ from it by days; OPEC dates
#' its accessions to the year; the African Union's table of joining dates
#' contradicts itself and its suspensions after coups, like ECOWAS's, are
#' dated unevenly; CARICOM's suspension of Haiti ends in June or July 2006
#' depending on the source; and the Pacific Islands Forum dates its
#' accessions to the year. A fabricated date is worse than an absent one, so
#' `country_groups(as_of =)` warns and falls back to the snapshot for those.
#' RCEP leaves out Myanmar, whose ratification the ASEAN Secretariat
#' questioned and whose date of entry into force is disputed. BRICS has ten
#' members and leaves out Saudi Arabia, which was invited in 2023 and has not
#' confirmed that it joined.
#'
#' Every membership was last verified against official sources on the date in
#' `attr(country_groups_history, "valid_through")` (2026-11-04). A spell still
#' open on that date is assumed to continue; the annual refresh re-verifies
#' each group.
#'
#' Dates are the treaty, accession or decision date where one exists; where
#' the sources give only the month, the 1st of that month (APEC's
#' accessions). The table is validated at build time against
#' [country_groups_tbl]: the members current today must reproduce the snapshot
#' exactly, for every group covered.
#'
#' @seealso [country_groups()], [in_group()], [country_timeline()]
#' @examples
#' # EFTA is the instructive one: most of its founders left, for the EU
#' subset(country_groups_history, group == "EFTA")
"country_groups_history"

#' Disputed territories
#'
#' Territories whose status is contested, recorded so that a map can say so.
#'
#' **This table records that a dispute exists and who the parties are. It does
#' not adjudicate, rank claims, or imply that any claim is better founded than
#' another.** Where it says "administered by" it means de facto control as
#' reported by the mapping sources the package already uses (Natural Earth), not
#' recognition, legitimacy or endorsement.
#'
#' @format A tibble with `r nrow(countryatlas::disputed_territories)` rows:
#' \describe{
#'   \item{territory}{Common name of the territory.}
#'   \item{iso3c}{ISO 3166-1 alpha-3 code where one exists, else `NA`. Most
#'     disputed territories have none, which is why they cannot appear in an
#'     `iso3c`-keyed dataset at all.}
#'   \item{administered_by}{The party in de facto control, or `NA` where none
#'     is. An ISO 3166-1 alpha-3 code where that party has one -- see the note
#'     on codes below.}
#'   \item{claimed_by}{Semicolon-separated claimants, coded as for
#'     `administered_by`.}
#'   \item{status}{One of `"un_member"`, `"un_observer"`,
#'     `"partially_recognised"`, `"administered"` or `"claimed"`.}
#'   \item{note}{One sentence of context, including why the row is here.}
#' }
#'
#' @section What reads these columns:
#' Nothing in the package does. The internal layer and note builders behind
#' `world_map(disputes = )` and [dispute_policy()] key on `iso3c` alone, and no
#' verb filters on the parties. `administered_by` and
#' `claimed_by` are here for your own filtering -- "show me everything Morocco
#' administers", "drop the territories with more than one claimant" -- and are
#' documented precisely so that such a filter is writable. Their contents are
#' validated at build time against the placeholder list below.
#'
#' @section The codes in `administered_by` and `claimed_by`:
#' Mostly ISO 3166-1 alpha-3, so they join the `iso3c` spine directly -- but not
#' entirely, and the exceptions are the point of the table. Six parties here are
#' entities ISO assigns no code to, and they are written with a mnemonic
#' placeholder instead: `ABK` (Abkhazia), `CYP-N` (Northern Cyprus), `OST`
#' (South Ossetia), `PMR` (Transnistria), `SAH` (the Sahrawi Arab Democratic
#' Republic) and `SOL` (Somaliland).
#'
#' Five of them -- `ABK`, `CYP-N`, `OST`, `PMR` and `SOL` -- appear in
#' `administered_by` for the like-named territory, which has no ISO code of its
#' own: the entity administers itself and ISO codes neither. `SAH` is the
#' exception and worth knowing about: it appears only as a *claimant*, of
#' Western Sahara, which ISO does code (`ESH`) and which `MAR` administers.
#'
#' None of the six are ISO codes, so none will resolve through
#' [convert_country()] or any other `iso3c` lookup. Filter them out with
#' `%in% country_codes()$iso3c` if you need a strictly ISO-keyed column.
#'
#' @section Scope:
#' A documented subset, not the roughly 188 disputed areas the EU's
#' data-visualisation guidance counts. The selection criterion is mechanical and
#' checkable: territories that appear as a distinct unit or a contested boundary
#' in Natural Earth at 1:110m or 1:50m, **and** have an ISO 3166-1 code, a
#' widely-used user-assigned code, or a standard "disputed" label in ISO, UN M49
#' or World Bank practice. That criterion requires nobody to judge the merits.
#'
#' @seealso [dispute_policy()], [check_dispute_coverage()], [world_map()]
#' @examples
#' disputed_territories[, c("territory", "iso3c", "status")]
"disputed_territories"

#' Dated World Bank classifications
#'
#' The World Bank's income groups, regions and lending categories, each row
#' dated, so a country can be classified as it was on any day the table
#' covers. [classify_countries()] reads it; [world_data()] and
#' [country_data()] take their `income` and `region` from it, as of the
#' current fiscal year.
#'
#' @format A tibble with one row per classification spell: `iso3c`, `scheme`
#'   (`"wb_income"`, `"wb_region"` or `"wb_lending"`), `value`, `from` and
#'   `to` (the spell runs from `from` up to but not including `to`; `NA` means
#'   open-ended, or, for `from`, in force since before the table's records
#'   begin), `source` and `note`.
#'   \describe{
#'     \item{`wb_income`}{One row per economy per World Bank fiscal year from
#'       FY1989 to FY2027, from the historical classification by income
#'       (OGHIST). Fiscal year *t* runs from 1 July *t*-1 to 30 June *t* and is
#'       set from GNI per capita for calendar year *t*-2; see
#'       [classify_countries()]. An economy the World Bank did not classify in a
#'       year has no row for it.}
#'     \item{`wb_region`}{The current regions, with the July 2025 change dated:
#'       Afghanistan and Pakistan are in South Asia until 1 July 2025 and in
#'       "Middle East, North Africa, Afghanistan & Pakistan" from then on, and
#'       the other members of that region carry its former name, "Middle East &
#'       North Africa", until the same date. No earlier region change is
#'       recorded.}
#'     \item{`wb_lending`}{The FY2027 lending categories (IDA, IBRD, Blend).
#'       Earlier years are not recorded.}
#'   }
#'
#'   The World Bank's codes for two former entities are recoded to ISO
#'   3166-3's (its `YUG`, Serbia and Montenegro, is `SCG`; its `YUGf`,
#'   Yugoslavia, is `YUG`), and the Channel Islands, which have no ISO code,
#'   are left out: the World Bank's `CHI` cannot be looked up, by design, since
#'   accepting one non-ISO code in one verb would break the `iso3c` key
#'   everywhere else. Taiwan, China (`TWN`) is classified here but not in the
#'   World Bank's API. The fiscal year the table reaches is its `"vintage"`
#'   attribute, and its last day the `"valid_through"` attribute
#'   (2027-06-30). A lookup after it is `NA`, with a warning (class
#'   `countryatlas_beyond_table`); [update_classifications()] fetches the
#'   fiscal years published since, and every lookup reads them too.
#' @source World Bank, "World Bank Country and Lending Groups" (CLASS) and the
#'   historical classification by income (OGHIST), both licensed CC BY 4.0;
#'   the July 2025 region change from the World Bank DataBank Metadata Glossary.
#'   Built by `data-raw/country_classifications.R`, which checks one class per
#'   economy per fiscal year, agreement with OGHIST's thresholds sheet, and the
#'   current classes against the World Bank API.
"country_classifications"
