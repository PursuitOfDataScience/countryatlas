# Auto-repair country names to their closest known match

**\[stable\]** The "act on it" companion to
[`check_country_match()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_country_match.md):
replaces unmatched country names with their closest known country name
(by string distance), but only when the match is confident enough, and
reports what it changed. Pipe the result into
[`standardize_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/standardize_country.md)
/
[`join_world()`](https://pursuitofdatascience.github.io/countryatlas/reference/join_world.md).

## Usage

``` r
repair_country_names(
  x,
  threshold = 0.2,
  origin = "country.name",
  quiet = FALSE,
  verbose = deprecated()
)
```

## Arguments

- x:

  A vector of country names.

- threshold:

  Maximum string distance to accept a repair (0 = identical, 1 =
  unrelated). Lower is stricter; default `0.2`. The distance is the edit
  distance ([`utils::adist()`](https://rdrr.io/r/utils/adist.html)) over
  the length of the longer name. It charges two edits for a
  transposition, so at the default threshold `"Germny"` is repaired (one
  edit out of seven characters, 0.14) but `"Frnace"` is *not* (two out
  of six, 0.33); raise `threshold` to 0.35 to take that one too. Check
  the reported substitutions rather than trusting them: `quiet = FALSE`
  (the default) prints them, and they are attached as the `"repairs"`
  attribute for programmatic checking.

- origin:

  countrycode origin scheme (default `"country.name"`).

- quiet:

  If `TRUE`, do not message the substitutions made (default `FALSE`), as
  [`audit_time_coverage()`](https://pursuitofdatascience.github.io/countryatlas/reference/audit_time_coverage.md)
  and
  [`check_dispute_coverage()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_dispute_coverage.md)
  say it.

- verbose:

  **\[defunct\]** Use `quiet` (inverted).

## Value

A character vector the same length as `x`, with confident misses
replaced by the closest known country name (others left unchanged). The
applied substitutions are attached as the attribute `"repairs"`.

## See also

[`check_country_match()`](https://pursuitofdatascience.github.io/countryatlas/reference/check_country_match.md)
for the report this acts on, and
[`dissolve_country()`](https://pursuitofdatascience.github.io/countryatlas/reference/dissolve_country.md)
for dissolved entities, which are deliberately not repaired.

## Examples

``` r
repair_country_names(c("United States", "Brzil", "Germny"))
#> ✔ Repaired 2 country names:
#> • "Brzil -> Brazil" and "Germny -> Germany"
#> [1] "United States" "Brazil"        "Germany"      
#> attr(,"repairs")
#> # A tibble: 2 × 2
#>   from   to     
#>   <chr>  <chr>  
#> 1 Brzil  Brazil 
#> 2 Germny Germany
```
