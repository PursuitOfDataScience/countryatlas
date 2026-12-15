# Runs last: every error raised through wdj_abort() during the suite must be
# headed by an export (see setup-error-attribution.R).

test_that("every error the suite raised is headed by an export", {
  seen <- do.call(rbind, error_heads$seen)
  skip_if(is.null(seen), "No error was raised before this file ran.")
  # `source_info(x) <- value`, written out for the replacement form.
  internal <- seen[seen[, "head"] != "<-", , drop = FALSE]
  internal <- internal[!duplicated(internal[, "head"]), , drop = FALSE]
  expect(
    !nrow(internal),
    paste(c("Errors headed by something other than an export:",
            sprintf("  %s: %s", internal[, "head"],
                    gsub("\\s+", " ", internal[, "message"]))),
          collapse = "\n"))
})

test_that("the trace is removed once the sweep has run", {
  skip_slow_on_cran()
  suppressMessages(untrace("wdj_abort", where = asNamespace("countryatlas")))
  expect_false(inherits(get("wdj_abort", asNamespace("countryatlas")),
                        "functionWithTrace"))
})
