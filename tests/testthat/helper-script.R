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

# The seeds of the first 10 rounds of the paper, known from base R in another
# process; read here, before a test changes folder
paper_round_seeds <- local({
    known <- utils::read.csv(test_path("fixtures", "round_seeds.csv"))
    as.integer(known$round_seed[known$seed == 27072017L])
})

# Stand-in of download.file(): the model repository from `hub`, the pinned encoders
# from `hub/pinned`; seen records paths and URLs, seen$warn warns, seen$fail is a 429
hub_download_file <- function(hub, seen) {
    roots <- c(
        sprintf("https://huggingface.co/%s/resolve/main/", dataset_names$models_repo),
        sprintf(
            "https://huggingface.co/%s/resolve/%s/",
            dataset_names$encoders_repo, dataset_names$encoders_revision
        )
    )
    folders <- c(hub, file.path(hub, "pinned"))
    function(url, destfile, ...) {
        at <- which(startsWith(url, roots))
        path <- if (length(at) == 1L) substring(url, nchar(roots[[at]]) + 1L) else url
        seen$downloads <- c(seen$downloads, path)
        seen$urls <- c(seen$urls, url)
        seen$timeout <- getOption("timeout")
        seen$headers <- list(...)$headers
        if (path %in% seen$fail) {
            stop("cannot open URL: HTTP status was '429 Too Many Requests'")
        }
        if (length(at) != 1L || !file.exists(file.path(folders[[at]], path))) {
            stop("cannot open URL: HTTP status was '404 Not Found'")
        }
        file.copy(file.path(folders[[at]], path), destfile, overwrite = TRUE)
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
# Puts a copy of an encoder among the pinned encoders of the stand-in
hub_put_encoder <- function(hub, file) {
    hub_put(hub, file, file.path("pinned", basename(file)))
}
# The stand-in encoders are not the files pinned on Hugging Face, so the copy
# of dataset.R that copy_dataset() made pins their sha256 instead
pin_encoders <- function(files) {
    methods <- sub("^ssl_(.*)_tcnn_model_2017_2024[.]rds$", "\\1", basename(files))
    sha256 <- vapply(files, dataset_names$file_sha256, character(1L))
    cat(
        sprintf('encoder_sha256[["%s"]] <- "%s"', methods, sha256),
        file = "analysis/sbsr2027/dataset.R", sep = "\n", append = TRUE
    )
}
