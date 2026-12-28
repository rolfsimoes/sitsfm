# The Hugging Face repositories that the scripts of the SBSR 2027 paper read;
# the data names are built from hf_owner, the encoders are pinned below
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
# the model repository mirrors the folder models/ that train_models.R writes
models_prefix <- "models"
# the three encoders of the paper, pretrained with batches of 128: files at the
# root of one repository, at one revision, each checked by its sha256
encoders_repo <- "rolfsimoes/encoders-cerrado-sbsr2027"
encoders_revision <- "831da612c5d6e7a5adf4f930f81c88cbca425698"
encoder_sha256 <- c(
    btwins = "f0b3d1347fffc6211b0c305cb31343391d65c6a4a1b16d1c108287082515d0ac",
    vicreg = "7a558656d80458cf9b8c5cf887c5472f1eb872560857d47ed863bcb31624233c",
    lejepa = "011215b0c1c5796f7f25de4b8b95930d192a40e92c00067b467d4dbaf1dbc9ec"
)
#
# Downloads one file of a repository at a revision; a temporary name and a rename
# leave no partial file. TRUE if it was written; otherwise FALSE, and the
# error or warning text of download.file() (the HTTP status) is a message,
# also for the warnings of a download that was written.
hf_download <- function(path, dest, repo = models_repo, revision = "main") {
    dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
    url <- sprintf("https://huggingface.co/%s/resolve/%s/%s", repo, revision, path)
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
# sha256 of a file, NA when it is missing; tools::sha256sum() came with R 4.5.0
file_sha256 <- function(file) {
    if (!file.exists(file)) {
        return(NA_character_)
    }
    if (exists("sha256sum", envir = asNamespace("tools"), inherits = FALSE)) {
        return(unname(tools::sha256sum(file)))
    }
    digest::digest(file = file, algo = "sha256", serialize = FALSE)
}
# TRUE if `file` is the pinned encoder of that sha256: the local file when it has
# it, else a download kept only when it has it; a failure keeps no downloaded file
hf_fetch_encoder <- function(file, sha256) {
    if (identical(file_sha256(file), sha256)) {
        return(invisible(TRUE))
    }
    tmp <- paste0(file, ".download")
    on.exit(unlink(tmp), add = TRUE)
    message("downloading ", basename(file), " from ", encoders_repo, " at ", encoders_revision)
    if (!hf_download(basename(file), tmp, repo = encoders_repo, revision = encoders_revision)) {
        return(invisible(FALSE))
    }
    if (!identical(file_sha256(tmp), sha256)) {
        warning(
            "the downloaded ", basename(file), " has not the sha256 pinned for it", call. = FALSE
        )
        return(invisible(FALSE))
    }
    if (!file.rename(tmp, file)) {
        warning("could not rename the downloaded encoder to ", file, call. = FALSE)
        return(invisible(FALSE))
    }
    invisible(TRUE)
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
