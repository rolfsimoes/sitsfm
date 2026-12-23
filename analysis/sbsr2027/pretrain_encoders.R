# Pretrain Barlow Twins, VICReg and LeJEPA as for the SBSR 2027 paper; not run for the paper,
# whose scripts read the pinned encoders of dataset.R and replace another file in encoders_dir
#
library(sits)
source("analysis/sbsr2027/dataset.R", local = TRUE)
#
# Folder of the encoders, seed, epochs, number of series the pretraining set
# must have, and methods
#
encoders_dir <- "./data/results/sbsr2027/encoders"
seed <- 27072017L # 27 Jul 2017, the first commit of the sits that continues today
epochs <- 150L
n_pretrain <- 647967L
methods <- c("btwins", "vicreg", "lejepa")
#
# Bands the encoders are pre-trained on
#
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
#
# Functions of this script
#
# The version number alone does not tell the sits of the paper: the sits of
# the paper is 2.0.0 with its last internal function, `.torch_threads_settable`
check_sits <- function(ns = asNamespace("sits"),
                       version = utils::packageVersion("sits")) {
    if (version == "2.0.0" &&
        exists(".torch_threads_settable", envir = ns, inherits = FALSE)) {
        return(TRUE)
    }
    stop(
        "this script needs sits 2.0.0 with the internal function ",
        ".torch_threads_settable(); the installed sits is ", version,
        call. = FALSE
    )
}
# Paths of the encoder of a method and of its metadata
encoder_files <- function(dir, method) {
    name <- file.path(dir, paste0("ssl_", method, "_tcnn_model_2017_2024"))
    list(rds = paste0(name, ".rds"), json = paste0(name, ".json"))
}
# The settings of the encoders of the paper; verbose shows each epoch in the log
ssl_method <- function(method, seed, epochs) {
    settings <- list(
        embedding_dim = 64L, epochs = epochs, batch_size = 2048L,
        encoder_model = sits_tempcnn(), verbose = TRUE, seed = seed
    )
    if (identical(method, "btwins")) {
        return(do.call(sits_ssl_barlow_twins, settings))
    }
    if (identical(method, "vicreg")) {
        return(do.call(sits_ssl_vicreg, settings))
    }
    if (identical(method, "lejepa")) {
        return(do.call(sits_ssl_lejepa, settings))
    }
    stop("unknown method ", method, call. = FALSE)
}
# Temporary names, and the encoder renamed first, so its md5 in the metadata
# is that of a whole file
save_encoder <- function(encoder, files, meta) {
    dir.create(dirname(files$rds), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(c(files$rds, files$json), ".tmp")
    saveRDS(encoder, tmp[[1L]])
    meta$encoder_md5 <- unname(tools::md5sum(tmp[[1L]]))
    jsonlite::write_json(
        meta, tmp[[2L]], auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null"
    )
    file.rename(tmp[[1L]], files$rds)
    file.rename(tmp[[2L]], files$json)
    invisible(files$rds)
}
# Done: the json names the seed of the script and the md5 of the saved encoder;
# it does not check the epochs, the set or the sits of the run
encoder_done <- function(files, seed) {
    if (!all(file.exists(files$rds, files$json))) {
        return(FALSE)
    }
    meta <- jsonlite::read_json(files$json)
    identical(meta$seed, seed) &&
        identical(meta$encoder_md5, unname(tools::md5sum(files$rds)))
}
check_sits()
#
# 1. Pretrain the encoders not done; the set is read only when one is left
#
files <- lapply(methods, function(method) encoder_files(encoders_dir, method))
names(files) <- methods
done <- vapply(methods, function(method) encoder_done(files[[method]], seed), logical(1L))
message(sprintf("%d of %d encoders are done", sum(done), length(methods)))
if (all(done)) {
    message("every encoder is done, nothing to pretrain")
} else {
    samples <- sits_from_hf(
        repo = dataset_repo,
        file = pretrain_file,
        type = "dataset"
    )
    # another set would give encoders that are not those of the paper
    if (nrow(samples) != n_pretrain) {
        stop(sprintf(
            "the pretraining set has %d series, the paper used %d", nrow(samples), n_pretrain
        ), call. = FALSE)
    }
    samples <- sits_select(samples, bands = bands6)
    sits_info <- utils::packageDescription("sits")
    sits_sha <- c(sits_info$RemoteSha, sits_info$GithubSHA1, "no-sha")[[1L]]
    torch_version <- if (requireNamespace("torch", quietly = TRUE)) {
        as.character(utils::packageVersion("torch"))
    } else {
        NA_character_
    }
    for (method in methods[!done]) {
        started <- Sys.time()
        encoder <- sits_pre_train(samples, ssl_method(method, seed, epochs))
        seconds <- as.numeric(difftime(Sys.time(), started, units = "secs"))
        meta <- list(
            method = method, seed = seed, epochs = epochs, n_samples = nrow(samples),
            sits_version = sits_info$Version, sits_sha = sits_sha,
            torch_version = torch_version,
            trained_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
            seconds = seconds
        )
        save_encoder(encoder, files[[method]], meta)
        message(sprintf("%s: pretrained on %d series in %.0f s", method, nrow(samples), seconds))
    }
}
