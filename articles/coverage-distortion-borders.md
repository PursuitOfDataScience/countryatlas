# Coverage, distortion and borders

The figures behind three of the claims in *Honest maps*, which keeps its
own figures to four so that it builds quickly on CRAN.

## When the missingness is the story

[`coverage_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/coverage_map.md)
draws which countries report a value, counted the way the caption of
every map counts them:

``` r

coverage_map(mapdf, co2_per_capita)
```

![Map of which countries report CO2 per
capita.](coverage-distortion-borders_files/figure-html/coverage-1.png)

## What a projection does to a circle

Each circle has the same radius on the ground; whatever the projection
does to them, it does to your data.

``` r

tissot_map("mercator")
```

![Tissot indicatrices on Mercator: circles stay circular but grow
enormously toward the
poles.](coverage-distortion-borders_files/figure-html/tissot-merc-1.png)

``` r

tissot_map("equal_earth")
```

![Tissot indicatrices on Equal Earth: ellipses shear but hold constant
area.](coverage-distortion-borders_files/figure-html/tissot-ee-1.png)

Mercator keeps every circle round and grows them without limit toward
the poles. Equal Earth keeps every circle’s area and shears the shapes
instead.

## The world of 1950

`attach_geometry(year = )` draws the borders of the year from CShapes,
colonies and dependencies included:

``` r

attach_geometry(snap[, c("iso3c", "gdp_per_capita")], year = 1950) |>
  world_map(gdp_per_capita, style = "quantile",
            title = "1950 borders, 1950 world")
```

![Choropleth drawn on 1950 borders including colonies and
dependencies.](coverage-distortion-borders_files/figure-html/hist-1.png)

Historical geometry is keyed on Gleditsch-Ward codes, since ISO 3166
dates from 1974 and never covered colonies; `country_join(key = "gwn")`
is the join that works before 1970.
