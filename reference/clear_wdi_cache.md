# Clear the World Bank cache (defunct)

**\[defunct\]**

`clear_wdi_cache()` was generalised into
[`clear_country_cache()`](https://pursuitofdatascience.github.io/countryatlas/reference/clear_country_cache.md)
in 3.0.0, which clears any source's cache, and deprecated in 4.0.0. It
is defunct in 5.0.0 and goes in 6.0.0: `clear_wdi_cache(disk)` is
`clear_country_cache("wdi", disk)`.

## Usage

``` r
clear_wdi_cache(disk = FALSE)
```

## Arguments

- disk:

  Unused: the function only says what to call instead.

## Value

Nothing; it always errors.

## Examples

``` r
clear_country_cache("wdi")   # instead of clear_wdi_cache()
```
