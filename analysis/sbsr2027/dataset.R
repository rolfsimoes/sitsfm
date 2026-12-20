# The Hugging Face repositories that the scripts of the SBSR 2027 paper read;
# every name is built from hf_owner, the only line that changes when the
# repositories move to e-sensing
#
hf_owner <- "rolfsimoes"
dataset_repo <- paste0(hf_owner, "/samples-cerrado-sbsr2027")
models_repo <- paste0(hf_owner, "/models-cerrado-sbsr2027")
# the files of the dataset
samples_file <- "train/cerrado-labelled-samples.parquet"
pretrain_file <- "pretrain/cerrado-pretrain-2017-2024.parquet"
labelled_vectors_files <- c(
    ae_centre_y = "train/cerrado-labelled-samples-alphaearth.parquet",
    tessera_unit_y = "train/cerrado-labelled-samples-tessera.parquet"
)
series_file <- "evaluation/cerrado-evaluation-2018.parquet"
vectors_files <- c(
    ae_centre_y = "evaluation/cerrado-evaluation-2018-alphaearth.parquet",
    tessera_unit_y = "evaluation/cerrado-evaluation-2018-tessera.parquet"
)
# the model repository mirrors the folders of the results: encoders/ holds
# what pretrain_encoders.R writes, models/ what train_models.R writes
encoders_prefix <- "encoders"
models_prefix <- "models"
#
# Downloads one file of the model repository; a temporary name and a rename
# leave no partial file. TRUE if it was written; otherwise FALSE, and the
# error or warning text of download.file() (the HTTP status) is a message,
# also for the warnings of a download that was written.
hf_download <- function(path, dest, repo = models_repo) {
    dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
    url <- sprintf("https://huggingface.co/%s/resolve/main/%s", repo, path)
    token <- Sys.getenv("HF_TOKEN")
    headers <- if (nzchar(token)) c(Authorization = paste("Bearer", token))
    tmp <- paste0(dest, ".tmp")
    # the default timeout of 60 s is short for a slow link
    old <- options(timeout = max(getOption("timeout"), 600))
    on.exit(options(old), add = TRUE)
    on.exit(unlink(tmp), add = TRUE)
    problems <- character()
    ok <- tryCatch(
        withCallingHandlers(
            download.file(url, tmp, mode = "wb", quiet = TRUE, headers = headers) == 0L,
            warning = function(w) {
                problems <<- c(problems, conditionMessage(w))
                invokeRestart("muffleWarning")
            }
        ),
        error = function(e) {
            problems <<- c(problems, conditionMessage(e))
            FALSE
        }
    )
    # a file of size 0 is a failed download, whatever the status
    if (ok && file.exists(tmp) && file.size(tmp) == 0L) {
        problems <- c(problems, "the file has size 0")
        ok <- FALSE
    }
    if (ok && file.exists(tmp) && file.rename(tmp, dest)) {
        if (length(problems) > 0L) {
            message("download of ", path, " gave warnings: ", paste(problems, collapse = "; "))
        }
        return(TRUE)
    }
    message("download of ", path, " from ", repo, " failed: ", paste(problems, collapse = "; "))
    FALSE
}
# Downloads the files that the local folder lacks, from the same relative path
# of the model repository; gives the paths that are still missing
hf_fetch <- function(files, dir, prefix) {
    for (file in files[!file.exists(files)]) {
        path <- file.path(prefix, substring(file, nchar(dir) + 2L))
        message("downloading ", path, " from ", models_repo)
        hf_download(path, file)
    }
    files[!file.exists(files)]
}
# The encoder of a method, when the local file is missing: its metadata too,
# and the md5 of the file must be the one the metadata name. TRUE if there is
# a checked encoder; on any failure neither file is kept, and it is FALSE.
hf_fetch_encoder <- function(files, dir) {
    if (file.exists(files$rds)) {
        return(invisible(TRUE))
    }
    unlink(files$json)
    left <- hf_fetch(c(files$rds, files$json), dir, encoders_prefix)
    # a metadata file that does not parse is a failure like a wrong md5
    named <- if (length(left) == 0L) {
        tryCatch(jsonlite::read_json(files$json)$encoder_md5, error = function(e) NULL)
    }
    ok <- length(left) == 0L && identical(named, unname(tools::md5sum(files$rds)))
    if (!ok) {
        if (length(left) == 0L) {
            warning("the downloaded ", files$rds, " is not the encoder its metadata name")
        }
        unlink(c(files$rds, files$json))
    }
    invisible(ok)
}
# The metadata (.json) of the models of the model repository, listed in its
# descriptor, as paths in dir. They go first into a folder next to dir; once
# all have arrived the descriptor is saved in dir as files.csv, and then they
# move into dir. With files.csv present, every run completes a missing .json,
# so a move that stopped is finished by the next run.
hf_fetch_model_metadata <- function(dir) {
    saved <- file.path(dir, "files.csv")
    listing <- saved
    if (!file.exists(saved)) {
        listing <- tempfile(fileext = ".csv")
        on.exit(unlink(listing), add = TRUE)
        if (!hf_download("descriptor/files.csv", listing)) {
            stop("no descriptor/files.csv in ", models_repo, call. = FALSE)
        }
    }
    prefix <- paste0(models_prefix, "/")
    listed <- tryCatch(utils::read.csv(listing), error = function(e) NULL)
    paths <- if ("file" %in% names(listed)) as.character(listed$file) else character()
    paths <- paths[startsWith(paths, prefix) & endsWith(paths, ".json")]
    if (length(paths) == 0L) {
        stop(
            "the descriptor of ", models_repo, " has no column file with models/*.json rows",
            call. = FALSE
        )
    }
    relative <- substring(paths, nchar(prefix) + 1L)
    files <- file.path(dir, relative)
    missing <- !file.exists(files)
    waiting <- paste0(dir, ".download")
    if (any(missing)) {
        left <- hf_fetch(file.path(waiting, relative[missing]), waiting, models_prefix)
        if (length(left) > 0L) {
            stop(
                length(left), " of ", sum(missing), " model metadata files of ", models_repo,
                " are not downloaded; the run stops with ", dir, " unchanged", call. = FALSE
            )
        }
    }
    if (!file.exists(saved)) {
        dir.create(dir, recursive = TRUE, showWarnings = FALSE)
        file.copy(listing, paste0(saved, ".tmp"), overwrite = TRUE)
        file.rename(paste0(saved, ".tmp"), saved)
    }
    for (i in which(missing)) {
        dir.create(dirname(files[[i]]), recursive = TRUE, showWarnings = FALSE)
        if (!file.rename(file.path(waiting, relative[[i]]), files[[i]])) {
            stop(
                "could not move ", file.path(waiting, relative[[i]]), " into ", dir,
                "; the files that arrived stay in ", waiting, " and a new run moves them",
                call. = FALSE
            )
        }
    }
    unlink(waiting, recursive = TRUE)
    invisible(files)
}
