# Spin the globe

**\[stable\]** An animated GIF of the world rotating on its axis: a
sequence of orthographic
[`globe_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/globe_map.md)
frames at evenly spaced central longitudes, assembled into a looping
animation with the optional `gifski` package. Embeds directly in R
Markdown / Quarto / a README.

## Usage

``` r
spin_globe(
  data,
  fill,
  lat = 20,
  n_frames = 60,
  fps = 15,
  geometry = c("polygon", "sf"),
  width = 480,
  height = 480,
  file = NULL,
  ...,
  backend = deprecated()
)
```

## Arguments

- data:

  A map-ready frame (see
  [`globe_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/globe_map.md)):
  a country-level frame with `iso3c` for the `"polygon"` backend, or an
  `sf` frame for `"sf"`.

- fill:

  The fill column (unquoted).

- lat:

  The latitude the globe is tilted toward (the viewer's eye line).

- n_frames:

  Number of frames in one full 360 degrees rotation.

- fps:

  Frames per second of the output animation.

- geometry:

  `"polygon"` (default; needs `mapproj`, no `sf`) or `"sf"`, as in
  [`attach_geometry()`](https://pursuitofdatascience.github.io/countryatlas/reference/attach_geometry.md).

- width, height:

  Pixel dimensions of the animation.

- file:

  Optional output path (`.gif`); a temporary file is used if `NULL`.

- ...:

  Passed to
  [`globe_map()`](https://pursuitofdatascience.github.io/countryatlas/reference/globe_map.md)
  (e.g. `fill` `style`, `palette`).

- backend:

  **\[deprecated\]** Use `geometry`.

## Value

The path to the written GIF, invisibly.

## Examples

``` r
# Two frames rather than the default 60, so this stays quick enough to be
# checked: \dontrun{} meant the example was never executed by anything, and
# an example nothing runs is an example free to rot.
# \donttest{
if (requireNamespace("mapproj", quietly = TRUE) &&
    requireNamespace("gifski", quietly = TRUE)) {
  # No sf required on the polygon backend.
  gif <- spin_globe(world_snapshot$countries, continent,
                    geometry = "polygon", style = "categorical",
                    n_frames = 2, width = 120, height = 120)
  file.exists(gif)   # written to a temporary file
}
#> [1] TRUE
# }
```
