# Train the models of the two experiments of the SBSR 2027 paper
#
library(sits)
source("analysis/sbsr2027/dataset.R", local = TRUE)
#
# Folders of the draws and the models, seed, training fractions in percent,
# number of rounds and methods
#
draws_dir <- "./data/results/sbsr2027/draws"
models_dir <- "./data/results/sbsr2027/models"
encoders_dir <- "./data/results/sbsr2027/encoders"
seed <- 27072017L # 27 Jul 2017, the first commit of the sits that continues today
percents <- c(1L, 5L, 10L, 15L, 20L, 25L, 50L, 75L, 100L)
n_rounds <- 10
methods <- c(
    "btwins", "vicreg", "lejepa", "ts_mlp6", "ts_tempcnn6", "ae_centre_y", "tessera_unit_y"
)
encoder_methods <- c("btwins", "vicreg", "lejepa")
#
# Bands the encoders were pre-trained on, which the series methods also
# use, and the AlphaEarth and TESSERA embeddings of the labelled samples
#
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
embeddings <- list(
    ae_centre_y = c(repo = dataset_repo, file = labelled_vectors_files[["ae_centre_y"]]),
    tessera_unit_y = c(
        repo = dataset_repo, file = labelled_vectors_files[["tessera_unit_y"]]
    )
)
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
# The seeds of the rounds: n_rounds numbers from 1 to 100000 drawn after
# set.seed(seed), as in draw_samples.R; the generator of the session is kept
round_seeds <- function(seed, n_rounds) {
    old_kind <- RNGkind()
    old_seed <- if (exists(".Random.seed", envir = globalenv())) {
        get(".Random.seed", envir = globalenv())
    }
    on.exit({
        RNGkind(old_kind[[1L]], old_kind[[2L]], old_kind[[3L]])
        if (is.null(old_seed)) {
            if (exists(".Random.seed", envir = globalenv())) {
                rm(".Random.seed", envir = globalenv())
            }
        } else {
            assign(".Random.seed", old_seed, envir = globalenv())
        }
    })
    set.seed(seed, kind = "Mersenne-Twister", normal.kind = "Inversion",
        sample.kind = "Rejection")
    sample.int(100000L, n_rounds)
}
# Every task of a fraction before the next, so the small fractions, which
# vary most between draws, end first; the order does not change a model
list_tasks <- function(percents, n_rounds, methods) {
    tasks <- expand.grid(
        method = methods, experiment = 1:2, round = seq_len(n_rounds),
        percent = as.integer(percents), stringsAsFactors = FALSE
    )
    rows <- order(
        tasks$percent, tasks$round, tasks$experiment, match(tasks$method, methods)
    )
    tasks <- data.frame(tasks[rows, c("experiment", "round", "percent", "method")])
    rownames(tasks) <- NULL
    tasks
}
# Paths of the model of a task and of its metadata
model_files <- function(dir, task) {
    name <- sprintf(
        "%s/experiment-%d/round-%02d/experiment_%d_round_%02d_%s_p%03d",
        dir, task$experiment, task$round,
        task$experiment, task$round, task$method, task$percent
    )
    list(rds = paste0(name, ".rds"), json = paste0(name, ".json"))
}
# Paths of the encoder of a method and of its metadata
encoder_files <- function(dir, method) {
    name <- file.path(dir, paste0("ssl_", method, "_tcnn_model_2017_2024"))
    list(rds = paste0(name, ".rds"), json = paste0(name, ".json"))
}
# TempCNN and the MLP, both with batches of 128, so no method trains with
# smaller batches than the others; the settings of sits are those of the paper
ml_method <- function(method, seed) {
    if (identical(method, "ts_tempcnn6")) {
        return(sits_tempcnn(batch_size = 128, seed = seed))
    }
    mlp_methods <- c(
        "btwins", "vicreg", "lejepa", "ts_mlp6", "ae_centre_y", "tessera_unit_y"
    )
    if (!method %in% mlp_methods) {
        stop("unknown method ", method, call. = FALSE)
    }
    sits_mlp(seed = seed)
}
# Stops unless the input has the samples in their order (number, labels and
# coordinates); then gives it their id, the row number the draws refer to
same_samples <- function(x, samples) {
    same <- nrow(x) == nrow(samples) &&
        identical(unname(as.character(x$label)), unname(as.character(samples$label))) &&
        max(abs(c(x$longitude - samples$longitude, x$latitude - samples$latitude))) < 1e-6
    if (!same) {
        stop("the input has not the samples in their order", call. = FALSE)
    }
    x$id <- samples$id
    x
}
# Temporary names, and the model renamed first: the evaluation takes a model
# as whole when its metadata are not older than it
save_model <- function(model, files, meta) {
    dir.create(dirname(files$rds), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(c(files$rds, files$json), ".tmp")
    saveRDS(model, tmp[[1L]])
    meta$model_md5 <- unname(tools::md5sum(tmp[[1L]]))
    jsonlite::write_json(
        meta, tmp[[2L]], auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null"
    )
    file.rename(tmp[[1L]], files$rds)
    file.rename(tmp[[2L]], files$json)
    invisible(files$rds)
}
# Stops, naming the first file, unless each draw file has the column round_seed
# equal to the seed of its round, so a draw of another seed is never trained on
check_draws <- function(files, rounds, seeds) {
    for (i in seq_along(files)) {
        # a file that does not read, as one of size 0, is a failure like a wrong seed
        draw <- tryCatch(utils::read.csv(files[[i]]), error = function(e) NULL,
            warning = function(w) NULL)
        ok <- "round_seed" %in% names(draw) && nrow(draw) > 0L &&
            isTRUE(all(draw$round_seed == seeds[[rounds[[i]]]]))
        if (!ok) {
            stop(
                "the draw file ", files[[i]], " is missing, does not read, or was not drawn ",
                "with the seed ", seeds[[rounds[[i]]]], " of its round: run draw_samples.R",
                call. = FALSE
            )
        }
    }
    invisible(TRUE)
}
# Done: metadata name the current draw, the seed, the seed of the round, the
# model md5 and, for an encoder method, the encoder md5 (NULL for the others)
is_done <- function(files, draw_md5, seed, round_seed, encoder_md5 = NULL) {
    if (!all(file.exists(files$rds, files$json))) {
        return(FALSE)
    }
    meta <- jsonlite::read_json(files$json)
    identical(meta$draw_md5, draw_md5) && identical(meta$seed, seed) &&
        identical(meta$round_seed, round_seed) &&
        identical(meta$encoder_md5, encoder_md5) &&
        identical(meta$model_md5, unname(tools::md5sum(files$rds)))
}
check_sits()
#
# 1. List the tasks; an encoder whose local file is not the pinned one is
#    downloaded, and the run stops if it is still not the pinned one
#
tasks <- list_tasks(percents, n_rounds, methods)
checked <- vapply(intersect(encoder_methods, tasks$method), function(method) {
    hf_fetch_encoder(encoder_files(encoders_dir, method)$rds, encoder_sha256[[method]])
}, logical(1L))
if (!all(checked)) {
    stop(
        "no encoder for ", paste(names(checked)[!checked], collapse = ", "), " in ",
        encoders_dir, " with the sha256 pinned in ", encoders_repo, " at ",
        encoders_revision, call. = FALSE
    )
}
files <- model_files(models_dir, tasks)
draw_files <- file.path(
    draws_dir, paste0("experiment-", tasks$experiment), sprintf("round_%02d.csv", tasks$round)
)
draw_md5 <- unname(tools::md5sum(draw_files))
# the md5 of each encoder, once; NA when the file is missing
encoder_md5 <- lapply(
    stats::setNames(nm = encoder_methods),
    function(method) unname(tools::md5sum(encoder_files(encoders_dir, method)$rds))
)
seeds <- round_seeds(seed, n_rounds)
first <- !duplicated(draw_files)
check_draws(draw_files[first], tasks$round[first], seeds)
done <- vapply(seq_len(nrow(tasks)), function(i) {
    is_done(
        list(rds = files$rds[[i]], json = files$json[[i]]), draw_md5[[i]], seed,
        seeds[[tasks$round[[i]]]], encoder_md5[[tasks$method[[i]]]]
    )
}, logical(1L))
message(sprintf("%d of %d models are done", sum(done), nrow(tasks)))
#
# 2. Read the labelled samples from Hugging Face; id is the row number, as
#    in the draws
#
samples <- sits_from_hf(
    repo = dataset_repo,
    file = samples_file,
    type = "dataset"
)
samples$id <- seq_len(nrow(samples))
#
# 3. Train the tasks not done of each method; the models reproduce only
#    when sits trains on a GPU
#
sits_info <- utils::packageDescription("sits")
sits_sha <- c(sits_info$RemoteSha, sits_info$GithubSHA1, "no-sha")[[1L]]
torch_version <- if (requireNamespace("torch", quietly = TRUE)) {
    as.character(utils::packageVersion("torch"))
} else {
    NA_character_
}
for (method in intersect(methods, tasks$method[!done])) {
    # the input of the method, built once: the 6 bands, the samples encoded,
    # or the embeddings
    started <- Sys.time()
    if (method %in% c("ts_mlp6", "ts_tempcnn6")) {
        input <- sits_select(samples, bands = bands6)
    } else if (method %in% encoder_methods) {
        encoder <- readRDS(encoder_files(encoders_dir, method)$rds)
        input <- same_samples(
            sits_encode(samples, encoder = encoder, gpu_memory = 80, batch_size = 1000 * 1000),
            samples
        )
    } else {
        input <- same_samples(
            sits_from_hf(
                repo = embeddings[[method]][["repo"]],
                file = embeddings[[method]][["file"]],
                type = "dataset"
            ),
            samples
        )
    }
    message(sprintf(
        "%s: input built in %.0f s", method,
        as.numeric(difftime(Sys.time(), started, units = "secs"))
    ))
    for (i in which(tasks$method == method & !done)) {
        task <- tasks[i, ]
        draw <- utils::read.csv(draw_files[[i]])
        # every model of a round, at any fraction, gets the seed of its round
        task_rng <- seeds[[task$round]]
        train <- input[input$id %in% draw$id[draw$percent <= task$percent], ]
        started <- Sys.time()
        model <- sits_train(
            samples = train,
            ml_method = ml_method(method, seed = task_rng)
        )
        meta <- list(
            experiment = task$experiment, round = task$round,
            percent = task$percent, method = method, seed = seed,
            round_seed = task_rng,
            n_train = nrow(train), draw_md5 = draw_md5[[i]],
            sits_version = sits_info$Version, sits_sha = sits_sha,
            torch_version = torch_version,
            trained_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
        )
        # a list entry set to NULL is dropped, so only encoder methods name one
        meta$encoder_md5 <- encoder_md5[[method]]
        save_model(model, list(rds = files$rds[[i]], json = files$json[[i]]), meta)
        message(sprintf(
            "experiment %d round %d %s %d%%: trained on %d samples in %.0f s",
            task$experiment, task$round, method, task$percent, nrow(train),
            as.numeric(difftime(Sys.time(), started, units = "secs"))
        ))
    }
}
