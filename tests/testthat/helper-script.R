# The functions a script of analysis/sbsr2027 defines at its top level, without
# running the rest of it (downloads, writes), so a test can call them on a
# stand-in. Their enclosure sees sits, as the script sees it after
# library(sits).
script_functions <- function(name) {
    file <- test_path("..", "..", "analysis", "sbsr2027", name)
    env <- new.env(parent = asNamespace("sits"))
    for (x in parse(file, keep.source = FALSE)) {
        is_function <- is.call(x) && as.character(x[[1L]]) %in% c("<-", "=") &&
            is.name(x[[2L]]) && is.call(x[[3L]]) &&
            identical(x[[3L]][[1L]], as.name("function"))
        if (is_function) eval(x, env)
    }
    env
}
