# Record the call that heads every error the package raises (T7).
#
# An error is read by its header, so "Error in `add_fill_scale()`" or
# "Error in `FUN()`" sends the reader into the package's internals instead of
# back to their own call. 3.0.0 swept the suite once by hand; this repeats
# the sweep on every run. wdj_abort() is traced from here on, and
# test-zzz-error-attribution.R, which runs last, fails on any header that is
# not an export.
#
# A header is judged by the function whose frame it names, not by how the
# call was written: an export is fine however the caller reached it
# (`adapters[[nm]](...)` in a test is still fetch_eurostat()); a package
# function called straight from a test is the test's own business; anything
# else -- an internal helper called by the package, a closure such as `FUN`
# or a tryCatch() handler -- is recorded. `call = NULL` means no header.
#
# The tracer must not force wdj_abort()'s default `call = caller_env()`: it
# runs inside eval(), whose frame would be taken for the caller. So the
# default is worked out from the frame stack, and only a `call` the caller
# passed is read.
error_heads <- new.env(parent = emptyenv())
error_heads$seen <- list()
local({
  ns <- asNamespace("countryatlas")
  exported <- lapply(getNamespaceExports("countryatlas"),
                     function(f) get(f, envir = ns))
  is_export <- function(fn) {
    any(vapply(exported, identical, NA, fn))
  }
  # The index of `env` on the frame stack: its first context (eval() opens
  # a second one on the same frame).
  frame_index <- function(env) {
    i <- which(vapply(sys.frames(), identical, NA, env))
    if (length(i)) i[1L] else NA_integer_
  }
  record <- function(abort_frame, defaulted, call, message) {
    if (!defaulted && is.null(call)) return(invisible())
    fr <- if (defaulted) {
      i <- frame_index(abort_frame)
      if (is.na(i)) return(invisible())
      p <- sys.parents()[i]
      if (p == 0L) return(invisible())
      sys.frame(p)
    } else if (is.environment(call)) call
    head <- NULL
    if (!is.null(fr)) {
      i <- frame_index(fr)
      if (is.na(i)) return(invisible())
      fn <- sys.function(i)
      if (is_export(fn)) return(invisible())
      env <- environment(fn)
      if (identical(env, ns)) {
        # An internal function: fine when a test called it directly.
        p <- sys.parents()[i]
        caller <- if (p == 0L) globalenv() else sys.frame(p)
        if (!identical(topenv(caller), ns)) return(invisible())
      } else if (!identical(topenv(env), ns)) {
        # Not the package's code (a test's own closure, or base eval()): the
        # header is the caller's, unless the package itself made that call.
        p <- sys.parents()[i]
        caller <- if (p == 0L) globalenv() else sys.frame(p)
        if (!identical(topenv(caller), ns)) return(invisible())
        call <- sys.call(i)
        head <- paste0("<other> ", paste(deparse(call[[1L]]), collapse = ""))
      }
      call <- sys.call(i)
    }
    if (!is.call(call)) return(invisible())
    if (is.null(head)) {
      head <- if (is.symbol(call[[1L]])) as.character(call[[1L]]) else
        paste(deparse(call[[1L]]), collapse = "")
    }
    what <- tryCatch(as.character(message[[1L]]), error = function(e) "")
    error_heads$seen[[length(error_heads$seen) + 1L]] <-
      c(head = head, message = substr(what, 1, 120))
    invisible()
  }
  error_heads$record <- record
  suppressMessages(trace(
    "wdj_abort", where = ns, print = FALSE,
    tracer = bquote(tryCatch(
      .(record)(environment(), missing(call),
                if (missing(call)) NULL else call, message),
      error = function(e) NULL))))
})
