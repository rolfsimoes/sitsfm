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

# The names of dataset.R, for the stand-ins of Hugging Face to compare with.
# The path is fixed here, before a test changes folder.
dataset_file <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "dataset.R"))
dataset_names <- new.env()
sys.source(dataset_file, envir = dataset_names)

# The scripts source dataset.R from the root folder, so a test that runs one
# in a temporary folder needs a copy there.
copy_dataset <- function() {
    dir.create("analysis/sbsr2027", recursive = TRUE, showWarnings = FALSE)
    file.copy(dataset_file, "analysis/sbsr2027/dataset.R")
}

# A stand-in of the model repository: its files are under `hub`, by path in
# the repository. This is the stand-in of download.file() that serves them,
# fails like a 404 for a file that is not there, and records each path asked
# in seen$downloads. A path in seen$warn is served with a warning and status 0;
# a path in seen$fail fails like a 429; the timeout and the
# headers of the last call are kept in seen$timeout and seen$headers.
hub_download_file <- function(hub, seen) {
    root <- sprintf("https://huggingface.co/%s/resolve/main/", dataset_names$models_repo)
    function(url, destfile, ...) {
        path <- if (startsWith(url, root)) substring(url, nchar(root) + 1L) else url
        seen$downloads <- c(seen$downloads, path)
        seen$timeout <- getOption("timeout")
        seen$headers <- list(...)$headers
        if (path %in% seen$fail) {
            stop("cannot open URL: HTTP status was '429 Too Many Requests'")
        }
        from <- file.path(hub, path)
        if (!startsWith(url, root) || !file.exists(from)) {
            stop("cannot open URL: HTTP status was '404 Not Found'")
        }
        file.copy(from, destfile, overwrite = TRUE)
        # a path in seen$warn is written with status 0 and a warning
        if (path %in% seen$warn) {
            warning("downloaded length 5 != reported length 9")
        }
        invisible(0L)
    }
}
# Puts a copy of a local file in the stand-in repository, under `path`
hub_put <- function(hub, file, path) {
    dir.create(dirname(file.path(hub, path)), recursive = TRUE, showWarnings = FALSE)
    file.copy(file, file.path(hub, path), overwrite = TRUE)
}
# The metadata of an encoder as pretrain_encoders.R writes them, for a file
write_encoder_json <- function(rds) {
    jsonlite::write_json(
        list(encoder_md5 = unname(tools::md5sum(rds))), sub("[.]rds$", ".json", rds),
        auto_unbox = TRUE
    )
}
