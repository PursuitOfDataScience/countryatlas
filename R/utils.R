# Internal utilities -----------------------------------------------------------

# Friendly abort/warn wrappers built on cli so messages are consistent.
# `.envir` is forwarded so cli `{}` interpolation resolves variables in the
# *caller's* environment, not inside these wrappers.
wdj_abort <- function(message, ..., call = rlang::caller_env(), class = NULL,
                      .envir = rlang::caller_env()) {
  cli::cli_abort(message, ..., call = call, .envir = .envir,
                 class = c(class, "countryatlas_error"))
}

# The frame of the verb a closure was written in, for `call =`. An error raised
# from a tryCatch() handler or an lapply() function written inline in a verb
# took the default caller_env(), the closure's own frame, so it was headed
# "Error in `value[[3L]]()`" (tryCatch's internal name for its handler) or
# "Error in `FUN()`" instead of naming the verb. The closure's enclosure is the
# verb's frame, so this holds only for a closure defined in the verb's body.
verb_env <- function(env = rlang::caller_env()) parent.env(env)

wdj_warn <- function(message, ..., class = NULL, .envir = rlang::caller_env()) {
  cli::cli_warn(message, ..., .envir = .envir,
                class = c(class, "countryatlas_warning"))
}

wdj_inform <- function(message, ..., .envir = rlang::caller_env()) {
  cli::cli_inform(message, ..., .envir = .envir)
}

# Gate an optional (Suggests) dependency. Used everywhere a heavy backend is
# touched so the base install stays light and the error is actionable.
# `version` is forwarded to check_installed() for the cases where merely having
# the package is not enough.
need_pkg <- function(pkg, reason = NULL, version = NULL,
                     call = rlang::caller_env()) {
  rlang::check_installed(pkg, reason = reason, version = version, call = call)
  invisible(TRUE)
}

has_pkg <- function(pkg) {
  isTRUE(requireNamespace(pkg, quietly = TRUE))
}

# Is a package installed? Deliberately *not* has_pkg(): requireNamespace() loads
# the namespace and so runs .onLoad, and comtradr's .onLoad creates
# ~/.cache/R/comtradr. That made merely asking "which sources are available?"
# write to the user's home filespace -- reported by R CMD check as a new file in
# another directory, and forbidden by CRAN policy. system.file() answers the
# same question without loading anything. Use this when surveying packages the
# caller is not about to call; use has_pkg() when the next line calls pkg::fun().
pkg_installed <- function(pkg) nzchar(system.file(package = pkg))

# Three verbs take column names as strings -- interpolate_missing(value),
# complete_years(value) and audit_coverage(indicator) -- while the nine verbs
# around them take a bare column through tidy eval. Writing the bare column
# that works everywhere else produced base R's "object 'v' not found", naming
# neither the argument nor the string it wanted. Only reached once evaluation
# has already failed, so a legitimate expression is never intercepted; and only
# a bare symbol (or c() of symbols) is claimed, so a real error still surfaces.
# Every caller raises it from the tryCatch() handler around that evaluation,
# hence verb_env() for the call.
abort_bare_column <- function(expr, arg, cnd,
                              call = verb_env(rlang::caller_env())) {
  bare <- is.symbol(expr) ||
    (is.call(expr) && identical(expr[[1L]], quote(c)) && length(expr) > 1L &&
       all(vapply(as.list(expr)[-1L], is.symbol, logical(1))))
  if (!bare) stop(cnd)
  txt <- vapply(if (is.symbol(expr)) list(expr) else as.list(expr)[-1L],
                as.character, character(1))
  shown <- if (length(txt) == 1L) {
    paste0(arg, ' = "', txt, '"')
  } else {
    paste0(arg, " = c(", paste0('"', txt, '"', collapse = ", "), ")")
  }
  wdj_abort(c(
    "{.arg {arg}} takes column names as strings.",
    "x" = "Got {.code {txt}} unquoted.",
    "i" = "Write {.code {shown}}."
  ), call = call, class = "countryatlas_bare_column")
}

# What a verb hands back after adding columns. as_tibble() was doing double
# duty at these return points: it normalised the class *and* dropped grouping.
# Removing it kept an sf frame alive -- join_world(geometry = "sf") |>
# share_of_world() |> world_map() had died on "`data` has no map geometry"
# because the class was gone while the geometry column remained -- but leaked a
# grouped input straight back out, which test-panel.R pins against. sf is the
# one class worth carrying through, since the map verbs require it; everything
# else becomes a tibble, as standardize_country()'s test has always required.
wdj_return_frame <- function(data) {
  # group_by_unit() adds this; drop it here, which is where every verb that
  # groups by unit already routes its result. Conditional on the frame still
  # being GROUPED by it, so a caller who happens to have a column of that name
  # does not lose it to a verb that never grouped by unit at all -- the other
  # .wdj_ columns are only ever touched by the one verb that creates them.
  if (".wdj_unit" %in% dplyr::group_vars(data)) data[[".wdj_unit"]] <- NULL
  if (inherits(data, "sf")) dplyr::ungroup(data) else tibble::as_tibble(data)
}

# Reshaping verbs -- tidyr::complete() and the joins -- return a plain tibble
# even when the input was `sf` and the geometry column came through untouched.
# The result then still holds a live `sfc` column, so no data is lost, but the
# class is gone and st_bbox()/geom_sf() refuse it until the caller thinks to
# run st_as_sf() again. Put the class back when the geometry actually survived,
# and leave the frame alone when it did not.
wdj_restore_sf <- function(out, template) {
  if (!inherits(template, "sf") || inherits(out, "sf")) return(out)
  col <- attr(template, "sf_column")
  if (is.null(col) || !col %in% names(out) || !inherits(out[[col]], "sfc")) {
    return(out)
  }
  # Cheap enough to be worth not trusting: a reshape can leave a geometry
  # column whose length no longer matches, and st_as_sf() would abort.
  tryCatch(sf::st_as_sf(out, sf_column_name = col), error = function(e) out)
}

# When values fail to resolve under one `origin` but every one of them is a
# valid code under a different one, the user picked the wrong `origin` rather
# than typing a bad country. This is the single most common way to misuse the
# name-matching verbs: `origin` defaults to "country.name" everywhere, so
# country_factsheet("FRA") -- the canonical ISO3 code -- was refused, and the
# advice was to run check_country_match(), which has nothing useful to say
# about a code. Name the origin that would have worked instead. Returns a
# ready-to-append cli bullet, or NULL when no other origin explains the input.
wdj_origin_hint <- function(bad, origin) {
  bad <- bad[!is.na(bad)]
  if (!length(bad)) return(NULL)
  for (cand in setdiff(c("iso3c", "iso2c", "country.name"), origin)) {
    ok <- suppressWarnings(countrycode::countrycode(
      bad, origin = cand, destination = "iso3c", warn = FALSE))
    if (!anyNA(ok)) {
      # qty(length(bad)), not qty(bad): cli reads a bare numeric as the
      # quantity and a bare character vector as something to pluralise over,
      # and only the explicit length is right for both.
      return(stats::setNames(sprintf(
        '{cli::qty(%d)}{?It resolves/They all resolve} under {.code origin = "%s"} -- try that instead.',
        length(bad), cand), "i"))
    }
  }
  NULL
}

# Resolve country identifiers to whichever code system is the join key.
#
# iso3c stays the default everywhere, and goes through wdj_to_iso3c() so it
# keeps the override table and the Kosovo special case. The COW and
# Gleditsch-Ward alternates exist for historical work, where ISO 3166 simply
# does not reach: it was first published in 1974 and never covered colonies.
# Those go straight to countrycode, which maintains the crosswalks.
wdj_to_key <- function(x, origin = "country.name", key = "iso3c",
                       custom_match = country_overrides(), side = NULL,
                       warn_unresolved = FALSE, arg = "origin",
                       call = rlang::caller_env()) {
  iso <- wdj_to_iso3c(x, origin = origin, custom_match = custom_match,
                      call = call, arg = arg)
  # Two different failures, and they need different sentences. This one is "the
  # name is not a country I know" -- reported here rather than by the caller
  # because only here are the two distinguishable: on an alternate key an
  # unresolvable name and a country COW/GW simply has no code for both arrive
  # as NA, and reporting them together told a caller who typed "Freedonia" that
  # it "resolved to iso3c but has no gwn code", which is false.
  if (isTRUE(warn_unresolved)) {
    raw <- as.character(x)
    bad <- unique(raw[is.na(iso) & !is.na(raw)])
    if (length(bad)) {
      where <- if (is.null(side)) "" else sprintf(" in %s", side)
      wdj_warn(c(
        "{length(bad)} value{?s}{where} did not resolve to a country and will
         join to nothing:",
        "*" = "{.val {utils::head(bad, 8)}}",
        "i" = "See {.fn check_country_match} for suggestions.",
        wdj_origin_hint(bad, origin)
      ))
    }
  }
  if (identical(key, "iso3c")) return(iso)
  out <- suppressWarnings(
    countrycode::countrycode(iso, "iso3c", key, warn = FALSE))
  # COW/GW cover sovereign states and not dependencies, so a modern dataset
  # loses Hong Kong, Puerto Rico and the rest. Say so once rather than letting
  # the join quietly shrink.
  lost <- sum(!is.na(iso) & is.na(out))
  if (lost) {
    # `side` names which table this refers to. A two-sided join calls this once
    # per side, so without it the user saw the same sentence twice with nothing
    # to distinguish the two.
    where <- if (is.null(side)) "" else sprintf(" in %s", side)
    # `{where}` sits between the count and `ha{?s/ve}`, and cli keys an
    # agreement marker to the most recent *interpolated value* -- a length-1
    # string here -- so however many countries were lost the verb came out
    # singular: "5 countries in `x` resolved to iso3c but has no cowc code."
    # cli::qty() re-keys it to the count explicitly. (Only literal markup such
    # as {.field iso3c} is safe to sit between a count and its agreement.)
    wdj_warn(c(
      "{lost} countr{?y/ies}{where} resolved to {.field iso3c} but
       ha{cli::qty(lost)}{?s/ve} no {.field {key}} code.",
      "i" = "COW and Gleditsch-Ward cover sovereign states, not dependencies
             and territories. They are the right key before 1970 and the wrong
             one after it."
    ))
  }
  out
}

# Every iso3c the package recognises: countrycode's own set plus Kosovo's
# user-assigned XKX, which has no codelist row at all. One definition, so the
# name-matcher, the World Bank aggregate filter and region resolution can't
# drift apart on what counts as a country.
wdj_known_iso3c <- function() {
  c(unique(stats::na.omit(countrycode::codelist$iso3c)), "XKX")
}

# Validate that columns exist before they are handed to ggplot2 / vctrs, which
# would otherwise report a bare "object 'x' not found" from deep inside a layer.
# The non-panel counterpart of check_panel_cols() in R/panel.R.
# A repeated header -- what read.csv(check.names = FALSE) gives you for a sheet
# with two `gdp` columns -- makes every by-name reference ambiguous, and the
# frame then goes through a dplyr pipeline that rebuilds it.
# interpolate_missing() already refused it; nothing else did. Ten verbs leaked
# tibble's "Column name `gdp` must not be duplicated. Use `.name_repair` to
# specify repair", which names tibble's internals rather than the caller's
# data, and two -- per_capita() and to_ppp() -- silently computed from
# whichever column `[[` reached first and dropped the other without a word.
# Checked here, where every verb already validates the columns it reads.
check_dup_cols <- function(data, arg = "data", call = rlang::caller_env()) {
  if (!is.data.frame(data)) return(invisible(TRUE))
  dup <- unique(names(data)[duplicated(names(data))])
  if (length(dup)) {
    wdj_abort(c(
      "{.arg {arg}} has {length(dup)} duplicated column name{?s}:",
      "*" = "{.val {dup}}",
      "i" = "Which one to read is ambiguous. Rename or drop the duplicate."
    ), call = call, class = "countryatlas_duplicate_columns")
  }
  invisible(TRUE)
}

# `arg` names the frame in the message. It was hardcoded to "data", which is
# right for the twenty-odd verbs whose frame argument is called that and wrong
# for the three whose is not: country_weights(w = ) reported `Columns "iso3c"
# and "neighbor" not found in `data`` and cartogram_diagnostics(x = ) reported
# `Column "nope" not found in `data``, naming an argument neither function has.
check_cols <- function(data, cols, arg = "data", call = rlang::caller_env()) {
  missing <- setdiff(cols, names(data))
  if (length(missing)) {
    # cli::qty(): with {?s} ahead of the value, cli reaches for the most
    # recent interpolation to get a quantity, and a *numeric* vector there is
    # read as the quantity itself, which must be length 1, so a length-2
    # numeric died on cli's own "length(object) == 1 is not TRUE" instead of
    # reporting the bad input. A character vector works, which is why this
    # only showed up for numeric arguments. qty(length(x)) states the count
    # outright; qty(x) on a numeric hits the same trap, since cli reads a
    # numeric as the count itself.
    wdj_abort("Column{cli::qty(length(missing))}{?s} {.val {missing}} not found in {.arg {arg}}.",
              call = call)
  }
  check_dup_cols(data, arg = arg, call = call)
  invisible(TRUE)
}

# Validate a scalar numeric argument. Without this, a typo or an NA reached base
# R and dependency internals unchecked and surfaced as "missing value where
# TRUE/FALSE needed", classInt's "n less than 2", or a PROJ error about lat_0 --
# none of which name the argument that was wrong.
check_number <- function(x, arg, lo = -Inf, hi = Inf,
                         call = rlang::caller_env()) {
  if (!is.numeric(x) || length(x) != 1L || !is.finite(x)) {
    # See check_string(): a function or environment cannot be formatted.
    wdj_abort(
      if (is.function(x) || is.environment(x)) "{.arg {arg}} must be a single finite number, not {.cls {class(x)[1]}}."
      else "{.arg {arg}} must be a single finite number, not {.val {x}}.",
      call = call
    )
  }
  # The comparison itself can fail. is.numeric() is TRUE for a units object
  # (sf's st_area()/st_distance() return them), but `x < lo` then raises the
  # units package's "both operands of the expression should be units objects"
  # -- so passing a computed threshold straight through gave a bare error from
  # units, naming neither the argument nor this package. Ask before comparing,
  # and say what to do about it. A plain classed numeric that does compare is
  # left alone.
  cmp <- tryCatch(x < lo || x > hi, error = function(e) NULL)
  if (is.null(cmp)) {
    wdj_abort(c(
      "{.arg {arg}} must be a plain number.",
      "x" = "Got {.cls {class(x)[1]}}, which cannot be compared with a number.",
      "i" = "Drop the unit first, e.g. {.code as.numeric({arg})}."
    ), call = call)
  }
  if (cmp) {
    wdj_abort(c(
      "{.arg {arg}} must be between {lo} and {hi}.",
      "x" = "Got {.val {x}}."
    ), call = call)
  }
  invisible(x)
}

# Today, for the code that reads a dated table: one seam for the clock tests,
# which move it past the end of the bundled classification.
wdj_today <- function() Sys.Date()

# A count or a step must be a whole number: n_classes = 2.7 silently became
# two classes, and step = 2.5 matched no year, after which the verb warned
# that there were no transitions.
check_whole <- function(x, arg, lo = -Inf, hi = Inf, call = rlang::caller_env()) {
  check_number(x, arg, lo = lo, hi = hi, call = call)
  if (x != round(x)) {
    wdj_abort(c("{.arg {arg}} must be a whole number.", "x" = "Got {.val {x}}."),
              call = call)
  }
  invisible(x)
}

# Engines that assemble their own plot take `...` and can do nothing with it.
# Report the names the caller actually used, falling back to a position for an
# unnamed one, so the message points at their code rather than at ours.
warn_dots_unused <- function(dots, engine, alternative) {
  if (!length(dots)) return(invisible(NULL))
  nm <- names(dots)
  if (is.null(nm)) nm <- rep("", length(dots))
  nm[!nzchar(nm)] <- paste0("..", seq_along(nm)[!nzchar(nm)])
  warn_engine_ignored(nm, engine, alternative)
}

# An adapter that reads its provider directly has nothing to hand `...` to.
# The 3.0.0 adapters passed it to a client package; a call written for one of
# those must hear that its arguments now go nowhere.
warn_adapter_dots <- function(dots, fn) {
  if (!length(dots)) return(invisible(NULL))
  nm <- names(dots)
  if (is.null(nm)) nm <- rep("", length(dots))
  nm[!nzchar(nm)] <- paste0("..", seq_along(nm)[!nzchar(nm)])
  wdj_warn(c(
    "{.fn {fn}} takes no further arguments and ignores
     {cli::qty(length(nm))}{?this one/these}: {.arg {nm}}.",
    "i" = "It reads its provider directly; see {.help countryatlas::{fn}}."
  ), class = "countryatlas_dots_unused")
  invisible(NULL)
}

# A derived column that comes out NA in every row means the verb accomplished
# nothing at all. Each of the verbs that calls this reads neighbouring rows, so
# the usual cause is a cross-section handed to a panel verb: there is no
# earlier year to compare against, and the result looks like a computation that
# ran rather than one with nothing to work on -- the same complaint
# per_capita(), to_ppp() and share_of_world() already answer for an unusable
# denominator.
#
# Requiring the source column to hold something separates "nothing to compute
# from" (worth saying) from "nothing was given" (the caller's own doing, and
# reported elsewhere). `env` is the calling verb's frame, so `needs` can
# interpolate that verb's own arguments; cli would otherwise evaluate it here,
# where they do not exist.
warn_all_na_result <- function(data, val_name, new_col, needs,
                               env = rlang::caller_env()) {
  v <- data[[new_col]]
  if (!length(v) || !all(is.na(v)) || all(is.na(data[[val_name]]))) {
    return(invisible(NULL))
  }
  per <- if ("iso3c" %in% names(data)) max(c(0L, table(data$iso3c))) else NA_integer_
  wdj_warn(c(
    "{.field {new_col}} came out {.val {NA}} for every row.",
    "!" = needs,
    "i" = if (!is.na(per) && per <= 1L) {
      "Each country appears once here, so there is no other row to compare it
       with. {.fn complete_years} builds the missing years if you have them."
    } else {
      "{.field {val_name}} is unchanged; only the derived column is empty."
    }
  ), class = "countryatlas_all_na_result", .envir = env)
  invisible(NULL)
}

# ifelse() derives its result from `test`, so on a zero-row frame neither branch
# is ever evaluated and it hands back `logical(0)` -- a logical column where the
# verb promises a numeric one. `if (!any(usable))` is also TRUE for logical(0),
# so the same sites warned "no usable denominator" about a frame with no rows to
# have one. world_table() and complete_years() already return early for this;
# these did not.
num_ifelse <- function(test, yes) {
  if (!length(test)) return(numeric(0))
  ifelse(test, yes, NA_real_)
}

# summary.lm() on a fit with (near-)zero residual variance emits base R's
# "essentially perfect fit: summary may be unreliable", which names neither the
# verb that fitted the model nor the column that caused it -- and for the
# internal log-t regression, names a model the caller does not know exists.
# Muffle it here and let each caller say something useful instead; the returned
# summary is unchanged, so nothing about the arithmetic moves.
#
# Whether it fired is recorded on the result rather than re-derived. Base R's
# own test is `resvar < (mean(fitted)^2 + var(fitted)) * 1e-30`, which is not
# the same thing as a high R-squared -- a flat fit through a constant response
# trips it at R-squared 0.29 -- so any second guess here could disagree with
# the summary it is describing. Reading the verdict off the warning cannot.
lm_summary <- function(fit) {
  perfect <- FALSE
  s <- withCallingHandlers(
    summary(fit),
    warning = function(w) {
      if (grepl("essentially perfect fit", conditionMessage(w), fixed = TRUE)) {
        perfect <<- TRUE
        invokeRestart("muffleWarning")
      }
    }
  )
  attr(s, "wdj_perfect_fit") <- perfect
  s
}

# TRUE when summary.lm() judged the fit exact, so the standard errors and
# p-values derived from it are numerically meaningless rather than merely
# small.
lm_perfect_fit <- function(s) isTRUE(attr(s, "wdj_perfect_fit"))

# Two reads of a ggplot object's innards, isolated here so there is one place
# to change. ggplot2 4.0.0 moved `ggplot` to S7 with `@` accessors and a
# compatibility layer over `$`; `$` still works, but relying on a
# compatibility layer for the life of the package is not a plan.
#
# get_labs() is the supported accessor and is exported from ggplot2 4.0; fall
# back to the list for anything older.
gg_title <- function(p) {
  if ("get_labs" %in% getNamespaceExports("ggplot2")) {
    ggplot2::get_labs(p)$title
  } else {
    p$labels$title
  }
}

# The plot's caption, read the same way, so a verb can add to it rather than
# replace what world_map() already wrote there.
gg_caption <- function(p) {
  cap <- if ("get_labs" %in% getNamespaceExports("ggplot2")) {
    ggplot2::get_labs(p)$caption
  } else {
    p$labels$caption
  }
  if (is.null(cap) || !is.character(cap) || !length(cap) || !nzchar(cap[1])) {
    return(NULL)
  }
  cap
}

# Captions are written as sentences, and ggplot2 never wraps text: a
# right-aligned caption longer than the plot is cut off at its left edge. The
# automatic ones run to 170 characters (coverage, the verb's notes, the
# source, and lisa_map()'s multiple-testing method), so at the default 7-inch
# width the start of the coverage statement was lost. Wrap at a width a
# 7-inch figure holds (theme_world_map() aligns the caption to the whole plot),
# keeping any line break a verb wrote itself; flat_caption() undoes it, for
# comparing captions and for appending to one.
wrap_caption <- function(x, width = 80L) {
  if (is.null(x) || !length(x) || is.na(x[1]) || !nzchar(x[1])) return(x)
  paras <- strsplit(x[1], "\n", fixed = TRUE)[[1]]
  paste(vapply(paras, function(s) paste(strwrap(s, width = width), collapse = "\n"),
               character(1), USE.NAMES = FALSE), collapse = "\n")
}

flat_caption <- function(x) {
  if (is.null(x)) return(x)
  gsub("[ \t]*\n[ \t]*", " ", x)
}

# The plot's own data slot. layer_data() is NOT the same thing -- that is the
# *computed* layer data, with the aesthetics resolved -- and the callers here
# want the frame that was handed in.
gg_plot_data <- function(p) {
  # inherits(), not methods::is(): "S7_object" is in the class vector, so this
  # needs no dependency on methods.
  if (inherits(p, "S7_object")) {
    out <- try(attr(p, "data", exact = TRUE), silent = TRUE)
    if (!inherits(out, "try-error") && !is.null(out)) return(out)
  }
  p$data
}

# Refuse an argument the verb sets itself.
#
# coverage_map(), classify_compare(), lisa_map() and od_map() draw through
# world_map() and pass `style`/`legend` themselves, so a caller supplying either
# through `...` got base R's "formal argument \"style\" matched by multiple
# actual arguments" -- naming neither the verb nor the reservation, while their
# help pages advertise `...` as "Passed to world_map()" with no exclusion and
# ?projection_compare next door offers `style` as an example of what to pass.
# Same treatment geom_country_labels() was given for the same class.
refuse_reserved_dots <- function(dots, reserved, verb,
                                 call = rlang::caller_env()) {
  hit <- intersect(reserved, names(dots))
  if (!length(hit)) return(invisible(NULL))
  wdj_abort(c(
    "{.fn {verb}} sets {cli::qty(length(hit))}{?this argument/these arguments}
     itself and cannot forward {cli::qty(length(hit))}{?it/them}:
     {.arg {hit}}.",
    "i" = "Everything else in {.arg ...} reaches {.fn world_map} as documented."
  ), call = call, class = "countryatlas_reserved_dots")
}

# An engine or backend that cannot honour an argument has to say so rather
# than accept it and draw something else. The polygon backend does this for
# `scale` / `projection` / `recenter`; the alternative engines did not, and
# quietly dropped whole groups of ggplot2-specific arguments.
# `cli::qty()` keys the agreement markers explicitly: {.arg {ignored}} is an
# interpolation, so anything after it would otherwise agree with the wrong
# number.
warn_engine_ignored <- function(ignored, engine, alternative) {
  if (!length(ignored)) return(invisible(NULL))
  wdj_warn(c(
    "{.val {engine}} does not support {cli::qty(length(ignored))}{?this
     argument/these arguments} and ignores {cli::qty(length(ignored))}{?it/them}:
     {.arg {ignored}}.",
    "i" = "Use {.code {alternative}} for {cli::qty(length(ignored))}{?it/them}."
  ), class = "countryatlas_engine_ignored")
  invisible(NULL)
}

# world_map()/globe_map() handed `palette` and the label strings straight to
# viridisLite and ggplot2. A length-2 `palette` reached a bare switch() and came
# back as base R's "EXPR must be a length 1 vector"; a numeric one was accepted
# without a word; and a length-2 `title`/`legend` was accepted too, after which
# ggplot2 drew both strings over each other. (Only `na_label` truncates to its
# first element, and that is by design -- there is one NA key.) world_query()
# validates the two of these four it takes, `palette` and `title`, so this closes
# the gap between the two entry points. Labels are length-checked but not
# type-checked -- ggplot2 renders `title = 2024` happily and rejecting that would
# be gratuitous -- whereas `palette` is documented as a *name*, so it has to be a
# single string.
check_label_args <- function(palette = NULL, title = NULL, legend = NULL,
                             na_label = NULL, call = rlang::caller_env()) {
  if (!is.null(palette)) check_string(palette, "palette", call = call)
  check_len1 <- function(x, arg) {
    if (is.null(x)) return(invisible(NULL))
    # A length-1 NA is the documented "leave the default formatter alone".
    if (length(x) != 1L) {
      wdj_abort(c(
        "{.arg {arg}} must be a single value.",
        "x" = "Got {length(x)} value{?s}.",
        "i" = "It labels one key, so only the first would have been used."
      ), call = call)
    }
    invisible(NULL)
  }
  check_len1(title, "title")
  check_len1(legend, "legend")
  # `na_label` is deliberately tolerant: discrete_na_labels() takes its first
  # element, because there is only one NA key to label, and a length-1 NA means
  # "leave the default formatter alone". Erroring here would break that contract
  # (and a test pins it), so say what is happening instead of doing it silently.
  if (!is.null(na_label) && length(na_label) > 1L) {
    wdj_warn(c(
      "{.arg na_label} has {length(na_label)} values but labels one key.",
      "i" = "Using {.val {as.character(na_label)[[1]]}}; the rest are ignored."
    ), call = call)
  }
  invisible(NULL)
}

# sf/s2/GEOS internals emit diagnostic notices that are noise here -- e.g.
# sf_use_s2()'s "Spherical geometry (s2) switched on/off" and st_intersection()/
# st_touches()'s "although coordinates are longitude/latitude, ... assumes that
# they are planar". Silence them two ways, because they arrive two ways: most are
# ordinary message() conditions, which have to be muffled or they escape to the
# caller's handlers even with the stream redirected; a few GDAL/GEOS diagnostics
# are written straight to stderr from C and are only caught by the sink. No
# countryatlas code emits its own messages inside these blocks, so muffling all
# of them here cannot swallow anything the user asked for.
quietly_sf <- function(expr) {
  con <- textConnection("wdj_sf_sink_buf", "w", local = TRUE)
  sink(con, type = "message")
  on.exit({
    sink(type = "message")
    close(con)
  }, add = TRUE)
  withCallingHandlers(expr, message = function(m) invokeRestart("muffleMessage"))
}

# Is this an R CMD check that caps core use? CRAN policy allows a check at most
# two cores, and R signals the cap through _R_CHECK_LIMIT_CORES_.
#
# `--as-cran` sets that to "TRUE" -- but only when it is not already set, so
# what actually arrives is whatever the check flavour or CI exported, and R's
# own parser for these variables (utils:::str2logical) reads "true", "True",
# "T", "1", "yes", "Yes" and "YES" as true as well. Testing for the literal
# string "TRUE" let every one of those through, and the fetch then forked
# detectCores() - 1 workers in the middle of a check.
#
# So invert the test: anything set that does not explicitly parse as *false*
# means "limit". That is the safe direction -- over-limiting costs a little
# parallelism in one check, under-limiting breaks a CRAN policy -- and it also
# covers "warn", where R reports core use rather than capping it.
check_limits_cores <- function() {
  val <- Sys.getenv("_R_CHECK_LIMIT_CORES_", "")
  nzchar(val) && !(ascii_lower(trimws(val)) %in% c("false", "f", "0", "no"))
}

# match.arg() reports R's anonymous "'arg' should be one of ..." -- naming
# neither the argument the caller passed nor the function they called. It does
# so *everywhere*, not just in helpers: the message is hard-coded, so calling it
# on a function's own formal reads no better. Exported functions therefore use
# rlang::arg_match(), which reads the choices off the formal and names both.
# check_choice() is the variant for helpers like wdj_crs(), which receive an
# already-extracted value and so must be told the argument name and the call to
# blame -- seventeen exported functions take `projection` and nine take `scale`,
# all routing through two helpers, so fixing it here fixes it everywhere.
check_choice <- function(x, arg, choices, call = rlang::caller_env()) {
  if (length(x) == 1L && is.character(x) && x %in% choices) return(x)
  # Refuse a function or an environment before anything tries to coerce it.
  # as.character() on the next line dies on both ("cannot coerce type
  # 'closure' to vector of type 'character'"), and {.val } in the message
  # below would too -- so the argument check crashed rather than reporting
  # what was wrong. See check_string() for the same guard.
  if (is.function(x) || is.environment(x)) {
    wdj_abort(c(
      "{.arg {arg}} must be one of {.val {choices}}.",
      "x" = "Got {.cls {class(x)[1]}}."
    ), call = call)
  }
  # A caller that passed nothing gets the documented default, exactly as
  # match.arg() would.
  if (length(x) == length(choices) && identical(as.character(x), as.character(choices))) {
    return(choices[1])
  }
  wdj_abort(c(
    "{.arg {arg}} must be one of {.val {choices}}.",
    "x" = if (length(x) != 1L) "Got {length(x)} values." else "Got {.val {x}}."
  ), call = call)
}

# The four source adapters are exported in their own right, so the validation
# fetch_indicator() does at the front door has to be repeated at each of them.
# Called directly with an empty vector they did no work and said nothing:
# lapply() produced no frames and Reduce() over an empty list returns NULL, so
# fetch_owid(NULL) handed back a silent NULL instead of an error, and
# fetch_comtrade(character(0)) leaked a bare "subscript out of bounds".
# It runs *before* need_pkg() so that a malformed call is reported as one
# whether or not the optional client happens to be installed -- which also
# keeps the test for it from having to be skipped on a machine without them.
check_indicator <- function(indicator, call = rlang::caller_env()) {
  if (!length(indicator) || !is.character(indicator)) {
    wdj_abort("{.arg indicator} must be a non-empty character vector.", call = call)
  }
  invisible(indicator)
}

# `top_n = Inf` is the documented way to say "no limit", so check_number() --
# which rejects non-finite values outright -- cannot validate it. Guarding with
# is.finite() alone was worse: everything is.finite() rejects then skipped
# validation entirely, so top_n = "5" and top_n = NA silently returned every row
# instead of five, and top_n = NULL failed on `if` with R's bare "argument is of
# length zero", naming neither the argument nor the function.
check_top_n <- function(x, arg = "top_n", call = rlang::caller_env()) {
  # See check_number(): `x < 1` raises units' own error for a units object,
  # before any of this package's checks can report the problem.
  if (is.numeric(x) && length(x) == 1L && !is.na(x) &&
      is.null(tryCatch(x < 1, error = function(e) NULL))) {
    wdj_abort(c(
      "{.arg {arg}} must be a plain number.",
      "x" = "Got {.cls {class(x)[1]}}, which cannot be compared with a number.",
      "i" = "Drop the unit first, e.g. {.code as.numeric({arg})}."
    ), call = call)
  }
  if (!is.numeric(x) || length(x) != 1L || is.na(x) || x < 1) {
    wdj_abort(c(
      "{.arg {arg}} must be a single number of at least 1, or {.code Inf} for
       no limit.",
      # See check_string(): a function or environment cannot be formatted.
      "x" = if (is.function(x) || is.environment(x)) "Got {.cls {class(x)[1]}}." else "Got {.val {x}}."
    ), call = call)
  }
  # `Inf` is the documented "no limit", and both callers gate on
  # is.finite(top_n) to detect it. A *finite* value past integer range slipped
  # through that gate and then broke on the coercion behind it:
  # as.integer(1e18) is NA, so utils::head(df, NA) surfaced base R's "invalid
  # 'n' - must contain at least one non-missing element, got none" -- a bare
  # simpleError with nothing in it naming top_n. Asking for at most 1e18 rows
  # of a 250-row table means the same thing as Inf, so normalise it rather
  # than rejecting a request that is merely redundant. Callers assign the
  # return value.
  if (x > .Machine$integer.max) return(invisible(Inf))
  invisible(x)
}

# A key that identifies nothing. `""` is not NA and every is.na() guard misses
# it, but read.csv() without na.strings = "" gives a blank for every empty cell
# and standardize_country("") already resolves to iso3c = NA -- so a blank code
# means the same thing as a missing one everywhere else in the package, and
# unit_key() was alone in accepting it as an identifier. Two blank-coded rows
# were therefore still one country: growth_rate() reported the same fabricated
# 899% it did for NA. Whitespace-only counts as blank too, with the [\h\v]
# class rather than trimws()'s ASCII-only default, for the same reason
# standardize_country() uses it.
blank_key <- function(x) {
  x <- as.character(x)
  is.na(x) | !nzchar(trimws(x, whitespace = "[\\h\\v]"))
}

# A value the map verbs can actually draw. is.na() alone misses an infinity,
# and every fill and size scale here renders one as no data (ggplot2 paints
# +/-Inf in `na.value`, and cut() puts it in no class), so a country holding
# Inf was drawn grey while the caption and map_provenance() counted it as
# shown. A category only needs the NA test.
has_value <- function(x) {
  if (is.numeric(x)) is.finite(x) else !is.na(x)
}

# How to name a unit in a message. unit_key() is built for grouping, and its
# fallback keys ("country\rFreedonia") are not for reading; a row with no code
# is named by whatever does identify it, the same columns in the same order.
unit_label <- function(df) {
  out <- as.character(df$iso3c)
  miss <- blank_key(out)
  for (nm in intersect(c("country", "group"), names(df))) {
    if (!any(miss)) break
    alt <- as.character(df[[nm]])
    take <- miss & !blank_key(alt)
    out[take] <- alt[take]
    miss <- miss & !take
  }
  out[miss] <- "(unidentified)"
  out
}

# Name the rows where two values about to be combined come from different
# years. country_data(latest = TRUE) takes each indicator's own most recent
# value and records it in `<indicator>_year`, so a row can hold GDP from 2023
# beside population from 2021; dividing one by the other is a number for no
# year at all. `ya` and `yb` are the year columns to compare, by default the
# companions of `a` and `b`; a verb that fetches its own denominator for
# `year` compares against that instead.
warn_mixed_years <- function(data, a, b, ya = paste0(a, "_year"),
                             yb = paste0(b, "_year"), what = "combines",
                             call = rlang::caller_env()) {
  if (!all(c(ya, yb) %in% names(data))) return(invisible(FALSE))
  y1 <- suppressWarnings(as.numeric(as.character(data[[ya]])))
  y2 <- suppressWarnings(as.numeric(as.character(data[[yb]])))
  bad <- !is.na(y1) & !is.na(y2) & y1 != y2
  if (!any(bad)) return(invisible(FALSE))
  detail <- sprintf("%s: %s %s, %s %s", unit_label(data[bad, , drop = FALSE]),
                    a, fmt_num(y1[bad]), b, fmt_num(y2[bad]))
  wdj_warn(c(
    "{sum(bad)} row{?s} {what} {.field {a}} and {.field {b}} from different
     years:",
    "*" = "{.val {utils::head(detail, 5)}}",
    "i" = 'Take one year for both with {.code latest = "common"} in
           {.fn country_data} or {.fn world_data}, or align the years first.'
  ), class = "countryatlas_mixed_years", call = call)
  invisible(TRUE)
}

# The grouping key for a per-country verb, and why iso3c alone is not it.
#
# `dplyr::group_by()` puts every NA in ONE group, so a panel carrying two rows
# whose iso3c did not resolve was treated as one country: growth_rate() reported
# the change from one unmatched row to the next -- 899% between two unrelated
# countries -- and lag_by_country(), diff_by_country(), index_to() and
# interpolate_missing() read across them the same way. Silently, and after
# standardize_country() had already warned that those names did not match, so
# the frame reaching these verbs is exactly the one a user is most likely to
# have.
#
# Fall back to whatever does identify the row, in the same c("country",
# "group") order distinct_countries() uses for its uncoded branch -- so an
# appended aggregate row (no iso3c, `country = "World"`) still groups as one
# series, which is what its owner meant. Where nothing identifies a row, give
# it a key of its own: a verb that reads a neighbouring row must not read
# across two unknown countries. Fallback keys carry the column they came from,
# so a label can never collide with a real iso3c or with another column's.
unit_key <- function(df) {
  key <- as.character(df$iso3c)
  miss <- blank_key(key)
  if (!any(miss)) return(key)
  key[miss] <- NA_character_
  for (nm in intersect(c("country", "group"), names(df))) {
    alt <- as.character(df[[nm]])
    take <- miss & !blank_key(alt)
    if (any(take)) key[take] <- paste0(nm, "\r", alt[take])
    miss <- is.na(key)
    if (!any(miss)) break
  }
  if (any(miss)) key[miss] <- paste0("\runidentified\r", which(miss))
  key
}

# Group a panel by unit_key() under a reserved name, so the verbs that read a
# neighbouring row group on something that actually identifies the row.
# wdj_return_frame() drops the column again, which is where every one of these
# verbs already routes its result.
group_by_unit <- function(df) {
  df[[".wdj_unit"]] <- unit_key(df)
  dplyr::group_by(df, .data$.wdj_unit)
}

# The sortable form of a `year` column. dplyr::arrange() and order() on a
# factor sort by LEVEL INDEX, not by the label, and a year column arrives as a
# factor more often than it looks: read.csv(stringsAsFactors = TRUE), several
# importers, and any deliberate factor(year) for plotting. A panel whose levels
# were c("2003", "2001", "2000", "2002") was therefore ordered 2003, 2001,
# 2000, 2002, and every verb that reads a *neighbouring* row read the wrong
# neighbour: lag_by_country() took the value from the wrong year and
# growth_rate() reported -0.75 where the series had doubled, with nothing said.
# Characters are coerced too, so a panel of "1999", "2000" sorts numerically
# rather than lexicographically. A column that is not numeric at all is handed
# back untouched, so a genuinely categorical period label still sorts by the
# order its own type defines. earliest_per_unit() below carried this coercion
# already; the seven arrange() sites that read neighbouring rows did not.
year_sort_key <- function(x) {
  chr <- if (is.factor(x)) as.character(x) else x
  if (is.character(chr)) {
    num <- suppressWarnings(as.numeric(chr))
    if (!all(is.na(num))) return(num)
  }
  # Deliberately the original `x` and not `chr`: a factor whose labels are not
  # years at all -- factor(c("pre-war", "post-war")) -- must keep sorting by
  # its own level order. Returning the character vector instead would have
  # silently re-sorted it alphabetically, which is the same class of bug in the
  # other direction.
  x
}

# The earliest row per unit, chosen explicitly rather than by position.
# distinct(.keep_all = TRUE) keeps whichever row comes *first in the frame* --
# the earliest year only if the caller happened to sort by year. Shuffle the
# same panel and rate_check() returned a different numerator for France,
# world_map() drew a different year, and nothing said so. Survivors keep their
# original relative order so nothing downstream sees a reordered frame.
#
# order() on a factor sorts by level index, not by the label, so a factored
# `year` (read.csv(stringsAsFactors = TRUE), or one factored for plotting) with
# levels 2002 < 2001 < 2000 would hand back the *latest* year while the caller
# was promised the earliest. Compare years as numbers where they are numbers,
# and fall back to the labels where they are not.
earliest_per_unit <- function(df, unit) {
  if (!nrow(df)) return(df)
  if (!"year" %in% names(df)) {
    return(df[!duplicated(df[[unit]]), , drop = FALSE])
  }
  yr <- year_sort_key(df$year)
  ord <- order(df[[unit]], yr, na.last = TRUE)
  keep <- ord[!duplicated(df[[unit]][ord])]
  df[sort(keep), , drop = FALSE]
}

# One row per country, without collapsing the countries that have no code.
# dplyr::distinct() treats NA as a value, so de-duplicating on iso3c alone folds
# every uncoded row into a single one: audit_coverage() named one unmatched
# country out of four (and divided every na_rate by the wrong n), while
# rate_check() and world_table() quietly returned three rows for a five-row
# input. Coded rows de-duplicate on the code; uncoded ones are not duplicates of
# each other, so they de-duplicate on whatever else identifies them -- which
# still keeps the polygon backend from counting one country once per vertex.
distinct_countries <- function(df, arg = "data") {
  if (!"iso3c" %in% names(df)) return(df)
  # Collapsing to one row per country is for repeated *geometry* rows, not for
  # time: handed a panel it keeps whichever row sorts first and presents that
  # year as the answer, with nothing to say a choice was made. Same class as
  # world_map()'s panel warning, so the verbs built for a panel can muffle it.
  if ("year" %in% names(df)) {
    yrs <- unique(stats::na.omit(df$year))
    if (length(yrs) > 1L) {
      wdj_warn(c(
        "{.arg {arg}} spans {length(yrs)} years, and this verb takes one row
         per country.",
        "x" = "Only the earliest year of each country is used; the rest are
               dropped.",
        "i" = "Filter to the year you mean first."
      ), class = "countryatlas_panel")
    }
  }
  # blank_key(), not is.na(): a blank code identifies no country either, and
  # sending it down the coded branch made several distinct unresolved rows one
  # "country" whose arbitrary row was then reported as the answer.
  na_rows <- blank_key(df$iso3c)
  coded <- df[!na_rows, , drop = FALSE]
  # The warning above promises "only the earliest year of each country is
  # used", but distinct(.keep_all = TRUE) keeps whichever row comes *first in
  # the frame* -- which is the earliest year only if the caller happened to
  # sort by year. Shuffle the same panel and rate_check() returned a different
  # numerator for France, world_map() drew a different year, and nothing said
  # so. Pick the earliest year explicitly, and keep the survivors in their
  # original relative order so nothing downstream sees a reordered frame.
  coded <- earliest_per_unit(coded, "iso3c")
  unc <- df[na_rows, , drop = FALSE]
  ukey <- intersect(c("country", "group"), names(unc))
  # The same rule as the coded rows above, not distinct()'s first row. These
  # two branches sat three lines apart and disagreed: a panel carrying an
  # unmatchable name in two years kept the earliest year for every country
  # that resolved and an arbitrary one for the country that did not.
  if (length(ukey) && nrow(unc)) {
    unc <- earliest_per_unit(unc, ukey[1])
  }
  dplyr::bind_rows(coded, unc)
}

# One row per key of a lookup the package fetched for itself. A raw World Bank
# frame can repeat an iso3c-year (two iso2c codes reaching one iso3c; see
# fetch_wdi()), and the join that reads it is declared many-to-one, so it would
# refuse a repeat that it used to fan out silently. country_data() keeps the
# first row of each key; so do the verbs that fetch on the caller's behalf.
one_per_key <- function(df, keys = c("iso3c", "year")) {
  df[!duplicated(df[, keys, drop = FALSE]), , drop = FALSE]
}

# Scalar-string validator, the character counterpart of check_number(). The
# string builders sprintf() their arguments, and sprintf() vectorises silently:
# a length-2 value duplicated a whole query clause, a length-0 one made the
# clause vanish, and NA became the literal text "NA".
check_string <- function(x, arg, allow_empty = FALSE,
                         call = rlang::caller_env()) {
  if (!is.character(x) || length(x) != 1L || is.na(x)) {
  # Functions and environments first: {.val } coerces to character, which
  # fails outright for those two ("cannot coerce type 'closure' to vector of
  # type 'character'"), so the validator's own error crashed instead of
  # reporting the bad input -- every check_string() caller inherited that.
  # length() is no defence: length() of a closure is 1, and
  # length(globalenv()) counts bindings, so an environment said "Got 5
  # values". Lists, matrices and formulas do coerce, so they keep the value
  # branch. Tested against is.function/is.environment rather than
  # !is.atomic(): is.atomic(NULL) is TRUE up to R 4.3 and FALSE from R 4.4, so
  # that would word the NULL message differently across the versions this
  # package supports.
    wdj_abort(c(
      "{.arg {arg}} must be a single string.",
      "x" = if (is.function(x) || is.environment(x)) "Got {.cls {class(x)[1]}}."
            else if (length(x) != 1L) "Got {length(x)} value{?s}."
            else "Got {.val {x}}."
    ), call = call)
  }
  if (!allow_empty && !nzchar(x)) {
    wdj_abort("{.arg {arg}} must not be an empty string.", call = call)
  }
  invisible(x)
}

# Scalar-logical validator. The bare `if (borders)` sites turned a bad value
# into one of four opaque base R errors ("missing value where TRUE/FALSE
# needed", "argument is of length zero", "the condition has length > 1",
# "argument is not interpretable as logical"), and the isTRUE() sites were
# quieter but worse: any non-TRUE value became FALSE, so `desc = "yes"` sorted
# ascending and `na.rm = "yes"` kept the NAs. Strict about type, as rlang is.
check_bool <- function(x, arg, call = rlang::caller_env()) {
  if (!is.logical(x) || length(x) != 1L || is.na(x)) {
    wdj_abort(c(
      "{.arg {arg}} must be {.code TRUE} or {.code FALSE}.",
      # See check_string(): a function or environment cannot be formatted.
      "x" = if (is.function(x) || is.environment(x)) "Got {.cls {class(x)[1]}}."
            else if (length(x) != 1L) "Got {length(x)} value{?s}."
            else "Got {.val {x}}."
    ), call = call)
  }
  invisible(x)
}

# Length validator for a vector that must line up with another. These were
# recycled with rep_len(), which accepts any length silently: gini(1:10,
# weights = c(1, 2)) returned 0.2902 -- a plausible number computed from an
# alternating 1,2 pattern -- instead of erroring.
check_along <- function(x, n, arg, along = "x", call = rlang::caller_env()) {
  if (length(x) != 1L && length(x) != n) {
    wdj_abort(c(
      "{.arg {arg}} must be length 1 or length {n}, to match {.arg {along}}.",
      "x" = "Got {length(x)} value{?s}."
    ), call = call)
  }
  invisible(x)
}

# rlang::as_name() on a missing argument raises `argument "x" is missing, with
# no default`, naming rlang's own parameter rather than the caller's -- useless
# to someone who simply forgot an argument. Name the real one instead.
quo_arg_name <- function(quo, arg, call = rlang::caller_env()) {
  if (rlang::quo_is_missing(quo)) {
    wdj_abort("{.arg {arg}} is required.", call = call)
  }
  # rlang::as_name() on anything that is not a symbol or a string throws its own
  # error -- "Can't convert a double vector to a string", or for `gdp + 1` the
  # even less helpful "Can't convert a call to a string". That names neither the
  # argument nor the function nor what was expected, and it reached the user
  # from all ~66 places this helper is called: every unquoted column argument in
  # the package. `world_map(d, gdp_per_capita + 1)` is a natural thing to try.
  expr <- rlang::quo_get_expr(quo)
  if (!rlang::is_symbol(expr) && !rlang::is_string(expr)) {
    shown <- paste(deparse(expr), collapse = " ")
    # Built as plain strings and interpolated whole: cli does not re-interpolate
    # a substituted value, whereas nesting {arg} inside {.code ...} here mangled
    # the message.
    hint <- if (rlang::is_call(expr, "$") && identical(expr[[2]], quote(.data))) {
      sprintf("Name the column directly: %s = %s.", arg,
              paste(deparse(expr[[3]]), collapse = " "))
    } else if (rlang::is_call(expr)) {
      sprintf(paste("Expressions are not evaluated here. Compute the column",
                    "first -- dplyr::mutate(data, my_col = %s) -- then pass",
                    "%s = my_col."), shown, arg)
    } else {
      sprintf("Pass the column unquoted (%s = my_col) or as a string.", arg)
    }
    wdj_abort(c("{.arg {arg}} must name a column, not {.code {shown}}.",
                "i" = "{hint}"), call = call)
  }
  rlang::as_name(quo)
}

# Companion to quo_arg_name(): the mapping to splice into aes(). quo_arg_name()
# deliberately accepts a column passed unquoted *or as a string* -- its own
# error hint says so, from all ~66 unquoted-column arguments in the package --
# and check_cols() then validates the string happily. But splicing the raw
# quosure into aes() honours only the unquoted form: `aes(fill = !!fill_q)`
# with `fill = "value"` maps the constant string "value", and ggplot2 reports
# it at *build* time as "Discrete value supplied to a continuous scale" (or,
# for style = "binned", "Binned scales only support continuous data") --
# naming neither the argument, nor the column, nor the fix. That is the exact
# failure quo_arg_name() exists to prevent, and it reached the package's most
# common call: world_map(d, "value") errored while world_map(d, value) drew.
# Build the mapping from the validated *name* instead -- identical to the
# symbol for the unquoted form, correct for the string, and ggplot2 unwraps
# `.data[["x"]]` to `x` for the legend title either way. The name is inlined
# with !! so the quosure does not depend on the caller's frame still being
# alive when the plot is built.
quo_col_mapping <- function(name) rlang::quo(.data[[!!name]])

# A number destined for a machine-readable string must not depend on the user's
# options(). options(OutDec = ",") -- normal in comma-decimal locales -- turned a
# PROJ string into "+lat_0=12,5", which PROJ rejects, and the resulting invalid
# CRS surfaced only later as sf's opaque "crs not found: is it missing?".
# options(scipen) can likewise render 100 as "1e+02". formatC() with an explicit
# decimal.mark is immune to both.
fmt_num <- function(x) {
  formatC(x, format = "f", digits = 10, drop0trailing = TRUE,
          decimal.mark = ".", big.mark = "")
}

# Two third-party routines mis-handle numbers under the user's formatting
# options, and both are reachable through this package: rmapshaper serialises
# `keep` for V8, which rejects the "0,1" that options(OutDec = ",") produces,
# and sf::st_graticule() overflows the node stack under a negative scipen.
# A negative scipen breaks far more than that, but not through anything this
# package does: `st_crs(paste0("EPSG:", 4326))` becomes "EPSG:4.326e+03" and a
# bare `ggplot(sf_obj) + geom_sf()` fails with "crs not found" on its own, as
# does `scale_colour_viridis_c()` with "Unknown white reference". Verified with
# countryatlas not even loaded, so there is nothing here to guard -- fmt_num()
# already immunises every PROJ string the package itself builds.
# Both are upstream bugs, but a comma-decimal locale is ordinary, so normalise
# the two options for the duration of such a call and restore them straight
# after. `expr` is a promise, so it is evaluated inside the changed options.
with_c_numbers <- function(expr) {
  old <- options(OutDec = ".", scipen = 0)
  on.exit(options(old), add = TRUE)
  force(expr)
}

# Arithmetic on a non-numeric value column gave either a column of NAs behind
# base R's "'/' not meaningful for factors" or an opaque error from inside dplyr
# -- gini() managed "missing value where TRUE/FALSE needed". A factor value
# column is easy to end up with (read.csv() on a column holding one stray
# non-numeric entry), so name the column and its type.
check_numeric_col <- function(data, col, call = rlang::caller_env()) {
  x <- data[[col]]
  if (!is.numeric(x)) {
    wdj_abort(c(
      "Column {.val {col}} must be numeric.",
      "x" = "It is {.obj_type_friendly {x}}.",
      "i" = "Convert it first, e.g. {.code as.numeric(as.character(x))}."
    ), class = "countryatlas_column_type", call = call)
  }
  invisible(x)
}

# Does this frame carry map geometry rather than one row per country? The
# polygon backend expands 249 countries into ~99,000 vertex rows, so a row-wise
# aggregate over it multiplies every country by its vertex count. Verbs that
# genuinely take one row per country de-duplicate on iso3c instead; this is for
# the ones that cannot, because repeated rows are also legitimate there (a
# panel).
has_map_geometry <- function(data) {
  is_sf(data) || all(c("long", "lat", "group") %in% names(data))
}

# Mid-range of a longitude vector, tolerating a country that crosses the
# antimeridian. mean(range(x)) is fine until the points sit either side of 180,
# where it returns roughly the antipode -- measured against the largest-piece
# centroid, Fiji was 177.8 degrees out (0.2 vs 178.0), New Zealand 169.6 and
# even the USA 96.6, its Aleutian tail dragging the mid-range to the Gulf of
# Guinea. Re-expressing in [0, 360) before averaging cuts those to 0.2, 6.9 and
# 31.4. It is an approximation, not the largest-piece rule: with no piece
# boundaries there is no way to tell a country straddling the line from one
# encircling the pole, so Antarctica moves from 0 to 180 -- equally arbitrary
# for a polar ring. Keep the `group` column and polygon_centroids() does it
# properly.
antimeridian_centre <- function(long) {
  long <- long[!is.na(long)]
  if (!length(long)) return(NA_real_)
  span <- diff(range(long))
  if (!is.finite(span) || span <= 180) return(mean(range(long)))
  shifted <- ifelse(long < 0, long + 360, long)
  ctr <- mean(range(shifted))
  if (ctr > 180) ctr - 360 else ctr
}

# The verbs that add a fixed-name column used to replace one the caller already
# had, in silence: a user's own `rank`, `percentile` or `<value>_share` column
# simply vanished. Warn rather than error -- re-running a verb on its own output
# is legitimate (and idempotent), it just should not be invisible.
warn_overwrite <- function(data, cols) {
  hit <- intersect(cols, names(data))
  if (length(hit)) {
    # cli takes the pluralisation quantity from the last number *before* the
    # marker, so {length(hit)} has to lead -- without it the warning itself
    # failed with "Cannot pluralize without a quantity".
    wdj_warn(c(
      "Overwriting {length(hit)} existing column{?s} in {.arg data}: {.val {hit}}.",
      "i" = "Rename {cli::qty(length(hit))}{?it/them} first to keep the original
             values."
    ))
  }
  invisible(data)
}

# Strip the polygon backend's positional columns, so a frame that has already
# been through attach_geometry() can be reduced to country level and re-attached
# to a *different* backend. Only the four positional columns go: `region` /
# `subregion` may well be the caller's own.
drop_map_geometry <- function(data) {
  data <- tibble::as_tibble(data)
  data[, setdiff(names(data), c("long", "lat", "group", "order")), drop = FALSE]
}

# Require map geometry, with one message wherever it is needed. Forgetting
# attach_geometry() is the easiest mistake in the package -- the other plotting
# verbs do not need it -- and without this it surfaced only when the plot was
# printed, as ggplot2's "Problem while computing aesthetics ... `.data$long`".
check_map_geometry <- function(data, call = rlang::caller_env()) {
  if (!has_map_geometry(data)) {
    wdj_abort(c(
      "{.arg data} has no map geometry.",
      "x" = "Expected {.field long}, {.field lat} and {.field group} columns, or an sf frame.",
      "i" = "Attach it first: {.code attach_geometry(data)}, or use
             {.fn join_world} on a frame keyed by country name."
    ), call = call)
  }
  invisible(TRUE)
}

# ASCII-only case folding. toupper()/tolower() follow LC_CTYPE, and in Turkish,
# Azeri and Crimean Tatar locales "i" and "I" are not each other's case pair:
# toupper("idn") is "IDN" in C but "\u0130DN" (dotted capital I) there, and
# tolower("ISO3C") is "iso3c" in C but "\u0131so3c" (dotless i) there. Every
# caller below folds an *identifier* -- an ISO 3166 code, a data frame column
# name, an alias key written as an ASCII literal in this source -- so the
# comparison target is ASCII by construction and the locale has no business in
# it. Left alone deliberately: the fuzzy matchers in diagnostics.R fold both
# sides at run time, so they stay self-consistent whatever the locale.
#
# Note this only makes *our* folding locale-proof. countrycode's country-name
# regexes are themselves locale-sensitive -- countrycode("Ireland") is NA under
# tr_TR -- which no amount of care here can repair.
ascii_upper <- function(x) {
  chartr("abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ", x)
}

ascii_lower <- function(x) {
  chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", x)
}


# Decide how many workers to use. Honours options(countryatlas.workers=) and
# falls back to all-but-one available core, capped at the work size.
wdj_workers <- function(n_tasks = Inf) {
  opt <- getOption("countryatlas.workers", NULL)
  if (!is.null(opt)) {
    # The option is advertised in NEWS, so a bad value is reachable, and it used
    # to reach mclapply(mc.cores = NA): "abc", NA and Inf all became NA workers
    # and surfaced as "missing value where TRUE/FALSE needed" from deep inside
    # the fetch, while c(2, 4) silently took the larger. A string that names a
    # number still works, as it always did.
    n <- suppressWarnings(as.numeric(opt))
    if (length(n) != 1L || !is.finite(n)) {
      wdj_abort(c(
        "{.code options(countryatlas.workers)} must be a single finite number.",
        "x" = if (length(n) != 1L) "Got {length(n)} values."
              else "Got {.val {opt}}."
      ), call = NULL)
    }
    # A number below one is still clamped rather than rejected: that never
    # caused the failure above, and the existing contract is only that the
    # count never drops below one.
    workers <- max(1L, as.integer(n))
  } else if (check_limits_cores()) {
    # CRAN policy: never use more than two cores under R CMD check.
    workers <- 2L
  } else {
    cores <- tryCatch(parallel::detectCores(), error = function(e) 1L)
    if (is.na(cores) || cores < 1L) cores <- 1L
    workers <- max(1L, cores - 1L)
  }
  # Clamp to at least one. Every branch above already guarantees it, and then
  # min(workers, n_tasks) undid the guarantee for n_tasks = 0 -- returning a
  # worker count of zero, which is what `mc.cores` refuses. wdj_lapply() happens
  # to short-circuit an empty input before it gets here, so nothing hits it
  # today; the point is that the contract this function documents should not
  # depend on its only caller remembering to.
  as.integer(max(1L, min(workers, n_tasks)))
}

# Parallel-or-serial lapply. Uses forking (parallel::mclapply) on Unix-alikes
# when it is worth it; falls back to a plain lapply everywhere else (Windows,
# single task, or when the user opts out). Keeps results in order and surfaces
# per-element errors instead of swallowing them.
wdj_lapply <- function(X, FUN, ..., parallel = TRUE, workers = NULL) {
  FUN <- match.fun(FUN)
  n <- length(X)
  if (n == 0L) return(list())

  use_parallel <- isTRUE(parallel) &&
    n > 1L &&
    .Platform$OS.type != "windows" &&
    has_pkg("parallel")

  if (!use_parallel) {
    return(lapply(X, FUN, ...))
  }

  if (is.null(workers)) workers <- wdj_workers(n)
  if (workers <= 1L) {
    return(lapply(X, FUN, ...))
  }

  res <- parallel::mclapply(X, FUN, ..., mc.cores = workers,
                            mc.preschedule = FALSE)
  errs <- vapply(res, inherits, logical(1), what = "try-error")
  if (any(errs)) {
    msg <- conditionMessage(attr(res[[which(errs)[1]]], "condition"))
    # "{msg}", not msg: a bullet is a cli template, so a brace in the worker's
    # own message got interpolated. A FUN failing with "bad json {\"a\": 1}"
    # reported "Could not evaluate cli `{}` expression: `\"a\"`" and the real
    # failure was gone. Interpolating the value passes it through verbatim.
    wdj_abort(c("Parallel computation failed.", "x" = "{msg}"), call = NULL)
  }
  res
}

# Validate a year (scalar or vector / range). World Bank data starts in 1960.
validate_years <- function(year, lo = 1960L,
                           call = rlang::caller_env()) {
  if (missing(year) || is.null(year)) {
    wdj_abort("{.arg year} is required.", call = call)
  }
  if (!is.numeric(year)) {
    wdj_abort("{.arg year} must be numeric, not {.cls {class(year)}}.", call = call)
  }
  if (anyNA(year)) {
    wdj_abort("{.arg year} must not contain missing values.", call = call)
  }
  # Before as.integer(), which turns an infinity into NA with base R's "NAs
  # introduced by coercion to integer range" -- so year = Inf leaked that
  # warning and was then told it contained missing values, which it did not.
  if (!all(is.finite(year))) {
    wdj_abort(c("{.arg year} must be finite.",
                "x" = "Got {.val {year[!is.finite(year)]}}."), call = call)
  }
  year <- as.integer(round(year))
  this_year <- as.integer(format(Sys.Date(), "%Y"))
  # `lo` is a parameter because the 1960 floor is the *World Bank's*, not a
  # property of a year. fetch_indicator() and compare_sources() are the generic
  # extension points -- any registered source, including a historical one --
  # and they inherited the floor, so fetch_indicator("my_source", years = 1850)
  # was refused on the World Bank's behalf. historical_geometry() already
  # sidesteps this validator with a comment saying exactly that. The WDI-backed
  # callers keep 1960; the registry gets a plausibility bound instead.
  if (any(year < lo) || any(year > this_year)) {
    wdj_abort(c(
      "{.arg year} must be between {lo} and {this_year}.",
      "x" = "Got {.val {range(year)}}."
    ), call = call)
  }
  sort(unique(year))
}

# Normalise the `indicator` argument into a named character vector of WDI codes.
# Accepts an unnamed vector (codes used as names too) or a named one.
normalize_indicator <- function(indicator) {
  if (is.null(indicator) || length(indicator) == 0L) return(NULL)
  nms <- names(indicator)                 # capture before as.character() drops them
  indicator <- as.character(indicator)
  if (is.null(nms)) nms <- rep("", length(indicator))
  blank <- !nzchar(nms)
  # For unnamed entries, fall back to a cleaned-up version of the code.
  nms[blank] <- make.names(indicator[blank])
  # make.unique(): make.names() alone left duplicates, and the merge downstream
  # uses suffix = c("", ".new") -- so world_data(2020, c(gdp = "A", gdp = "B"))
  # silently returned both `gdp` and `gdp.new` rather than one column or an
  # error.
  if (anyDuplicated(nms)) {
    dup <- unique(nms[duplicated(nms)])
    wdj_warn(c(
      "{length(dup)} indicator name{?s} {?is/are} used more than once:
       {.val {dup}}.",
      "i" = "Made unique with a suffix; name each indicator distinctly to
             choose the columns yourself."
    ), class = "countryatlas_duplicate_indicator")
    nms <- make.unique(nms, sep = "_")
  }
  stats::setNames(indicator, nms)
}

# The income factor ordering used throughout the package.
income_levels <- function() {
  c("Not classified", "Low income", "Lower middle income",
    "Upper middle income", "High income")
}

# Standardise the assorted WDI income spellings to the canonical levels.
clean_income <- function(x) {
  x <- as.character(x)
  x[x %in% c("Not Classified", "Not classified", "NA", "Aggregates")] <- "Not classified"
  factor(x, levels = income_levels())
}

# The European microstates have no polygon in Natural Earth at 110m, so they
# contribute nothing to country_borders() / neighbors() at the default scale.
# Both lists are pinned by a test against scale = "medium", which does have
# them, so a Natural Earth update cannot leave these silently stale.
WDJ_MICROSTATES <- c("AND", "LIE", "MCO", "SMR", "VAT")
WDJ_MICROSTATE_NEIGHBOURS <- list(
  AUT = "LIE", CHE = "LIE", ESP = "AND", FRA = c("AND", "MCO"),
  ITA = c("SMR", "VAT")
)

# "1 country" / "240 countries", for the plain-text captions and print blocks
# that cannot use cli's {?s}. sprintf() alone gave "All 1 countries shown."
countries_noun <- function(n) if (isTRUE(n == 1L)) "country" else "countries"

# A year arrives as a number, a Date, or a string, and the source decides
# which. Providers disagree and `...` forwards to their client, so a caller
# can change it: eurostat's time_format = "num" gives a
# numeric year, "raw" a character one, the default a Date. OECD's Time is
# usually a character year, sometimes "2020-Q1", occasionally a Date. Reading
# each with a single assumption failed either loudly or -- worse -- quietly:
# format(numeric, "%Y") is base R's opaque "invalid 'trim' argument", while
# as.integer() on a Date returned 18262, the day count, as the year. The
# same assumption sat in audit_time_coverage(), where a Date year column
# turned the whole existence audit into nonsense.
read_year <- function(x, source_label, .envir = rlang::caller_env()) {
  # Pre-rendered with format_inline(), because cli does not re-interpolate a
  # substituted value: `{source_label}` in the warning below printed the label
  # verbatim, so three of the six call sites emitted raw markup at the user --
  # "{.arg data}: 2 time values are not a year", and "Source {.val {source}}:"
  # from the public extension point, where the braces also referenced a
  # variable that only exists in the caller. Hence .envir.
  source_label <- cli::format_inline(source_label, .envir = .envir)
  yr <- if (inherits(x, "Date") || inherits(x, "POSIXt")) {
    as.integer(format(x, "%Y"))
  } else {
    # "2020", "2020-01-01", "2020-Q1", "2020M01" and numeric 2020 all lead
    # with the four-digit year.
    suppressWarnings(as.integer(substr(as.character(x), 1L, 4L)))
  }
  # Two ways to be unusable, and both were silent: a value that parsed to
  # something implausible (a Date read as 18262), and one that did not parse at
  # all ("junk" -> NA). Turning a whole column of either into NA without a word
  # leaves a panel with no years and no explanation.
  bad <- (!is.na(yr) & (yr < 1500L | yr > 2200L)) | (!is.na(x) & is.na(yr))
  if (any(bad)) {
    wdj_warn(c(
      "{source_label}: {sum(bad)} time value{?s} {?is/are} not a year and
       {?is/are} dropped.",
      # head(), not [1:min(4L, sum(bad))]: sum(bad) counts bad *rows* while
      # unique() returns distinct *values*, so a column of one repeated
      # placeholder -- "N/A", "..", "-", the common case -- padded the list
      # with phantom NAs: `"N/A", NA, NA, and NA`.
      "*" = "{.val {utils::head(unique(as.character(x)[bad]), 4L)}}",
      "i" = "Expected a year, a date, or a string starting with one."
    ), class = "countryatlas_bad_year")
    yr[bad] <- NA_integer_
  }
  yr
}

