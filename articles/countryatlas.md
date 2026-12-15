# Get started with countryatlas

**countryatlas** gets country data onto a map with ISO codes as the one
join key. Everything here runs offline, on the bundled `world_snapshot`.

## One key for every spelling

Country names never line up across sources.
[`standardize_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/standardize_country.md)
adds the ISO code, matching names in a dozen languages:

``` r

d <- data.frame(country = c("Cote d'Ivoire", "Korea, Rep.", "Deutschland", "U.K."))
standardize_country(d, country, add = "iso3c")
#> # A tibble: 4 × 2
#>   country       iso3c
#>   <chr>         <chr>
#> 1 Cote d'Ivoire CIV  
#> 2 Korea, Rep.   KOR  
#> 3 Deutschland   DEU  
#> 4 U.K.          GBR
```

[`country_join()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_join.md)
reconciles two tables keyed on different spellings before it joins them:

``` r

left <- data.frame(country = c("Czechia", "South Korea", "Viet Nam"),
                   gdp = c(28, 33, 4))
right <- data.frame(nation = c("Czech Republic", "Korea, Rep.", "Vietnam"),
                    pop = c(10.9, 51.7, 100.3))
country_join(left, right, country, nation)
#> # A tibble: 3 × 5
#>   country       gdp iso3c nation           pop
#>   <chr>       <dbl> <chr> <chr>          <dbl>
#> 1 Czechia        28 CZE   Czech Republic  10.9
#> 2 South Korea    33 KOR   Korea, Rep.     51.7
#> 3 Viet Nam        4 VNM   Vietnam        100.
```

Names that resolve to no country are reported rather than dropped in
silence, and
[`check_country_match()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_country_match.md)
suggests what was meant.

## An equal-area map that states its coverage and source

[`world_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/world_map.md)
draws in Equal Earth by default, colours in quantile classes, and writes
the coverage and the data’s source into the caption:

``` r

world_map(attach_geometry(world_snapshot$countries), gdp_per_capita)
```

![World map of GDP per capita in five quantile classes, Equal Earth
projection, with a caption giving coverage and
source.](countryatlas_files/figure-html/map-1.png)

With a connection, `world_data(2024)` fetches the same table live from
the World Bank, and
[`fetch_indicator()`](https://pursuitofdatascience.github.io/countryatlas/reference/fetch_indicator.md)
reaches any provider in
[`country_sources()`](https://pursuitofdatascience.github.io/countryatlas/reference/country_sources.md).

## Memberships and income groups as of any date

Group memberships and World Bank classifications are dated, so each row
of a panel is read as of its own year:

``` r

in_group(c("GBR", "GBR"), "EU", origin = "iso3c", as_of = c(2016, 2021))
#> [1]  TRUE FALSE
classify_countries(data.frame(iso3c = "VNM", year = c(2026, 2027)), "income")
#>   iso3c year              income
#> 1   VNM 2026 Lower middle income
#> 2   VNM 2027 Upper middle income
```

When the World Bank publishes a new fiscal year’s classes on 1 July,
[`update_classifications()`](https://pursuitofdatascience.github.io/countryatlas/reference/update_classifications.md)
fetches them.

## Where next

- *Joining your own data*: a frame keyed on messy names, onto a map.
- *Panels done right*: years as first-class keys, lags and aggregates
  that report their coverage.
- *Honest maps*: classification, missing data and projections.
- *Data you can trace*: sources, World Bank releases and provenance.
- The website’s articles: the gallery of every map type, the full
  introduction, spatial statistics, rates, and more.
