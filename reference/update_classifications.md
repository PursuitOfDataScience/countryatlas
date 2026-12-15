# Fetch the current World Bank classification

**\[experimental\]** The bundled
[country_classifications](https://pursuitofdatascience.github.io/countryatlas/reference/country_classifications.md)
end with the last fiscal year a release carried. The World Bank
publishes each fiscal year's income groups, regions and lending
categories on 1 July; `update_classifications()` reads them from the
World Bank's API and keeps them in the package cache, where
[`classify_countries()`](https://pursuitofdatascience.github.io/countryatlas/reference/classify_countries.md),
[`world_data()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_data.md)
and
[`country_data()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_data.md)
find them. It never runs by itself.

## Usage

``` r
update_classifications()
```

## Value

Invisibly, a tibble of the economies whose class changed, with `iso3c`,
`scheme` (`"income"`, `"region"` or `"lending"`), `before` and `after`,
and the attributes `fiscal_year` (the year written, `NA` when nothing
was) and `downloaded`.

## What it checks before writing

Nothing is written unless the answer passes every check: one class per
economy, labels the package knows, at least 200 economies, and no more
than 15 changes of income group from the year before (FY2027 had six). A
breach is an error and writes nothing.

The API can lag 1 July. If it still serves the classes of the last
fiscal year the package has, nothing is written and a message says so;
run it again later. Taiwan, China is in the bundled table but not in the
API, so past the bundled table its income stays `NA`, and the report
names it. The Channel Islands (`CHI`) are classified by the World Bank
but have no ISO 3166 code, so they are left out, as in the bundled
table.

`clear_country_cache("classifications")` removes the fetched rows.

## See also

[`classify_countries()`](https://pursuitofdatascience.github.io/countryatlas/reference/classify_countries.md),
[country_classifications](https://pursuitofdatascience.github.io/countryatlas/reference/country_classifications.md)

## Examples

``` r
if (FALSE) { # \dontrun{
update_classifications()
classify_countries(data.frame(iso3c = "VNM", year = 2028), "income")
} # }
```
