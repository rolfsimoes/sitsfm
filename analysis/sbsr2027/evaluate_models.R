# Predict the evaluation points of 2018 with the models of the SBSR 2027
# paper; score_models.R scores the predictions
#
library(sits)
source("analysis/sbsr2027/dataset.R", local = TRUE)
#
# Evaluation points on Hugging Face, folders of the models and the
# predictions, the methods, and the seed and number of rounds of the training
#
models_dir <- "./data/results/sbsr2027/models"
encoders_dir <- "./data/results/sbsr2027/encoders"
predictions_dir <- "./data/results/sbsr2027/predictions"
# the draws beside the models folder, as train_models.R writes them
draws_dir <- file.path(dirname(models_dir), "draws")
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
series_methods <- c("ts_mlp6", "ts_tempcnn6")
encoder_methods <- c("btwins", "vicreg", "lejepa")
train_seed <- 27072017L
n_rounds <- 10L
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
# Stops, naming the first model, unless its metadata name the seed of the
# paper and the seed of its round, as train_models.R writes them
check_seeds <- function(json, seed, seeds) {
    for (file in json) {
        meta <- tryCatch(
            jsonlite::read_json(file),
            error = function(e) list(), warning = function(w) list()
        )
        round <- if (length(meta$round) == 1L) as.integer(meta$round) else NA_integer_
        ok <- identical(meta$seed, seed) && round %in% seq_along(seeds) &&
            identical(meta$round_seed, seeds[[round]])
        if (!ok) {
            stop(
                "the model ", file, " was not trained with the seed ", seed,
                " and the seed of its round: train it again with train_models.R",
                call. = FALSE
            )
        }
    }
    invisible(TRUE)
}
# Stops, naming the first model, when a draws folder exists and its metadata
# do not name the md5 of the draw file of its experiment and round
check_draw_md5 <- function(json, draws_dir) {
    if (!dir.exists(draws_dir)) {
        message("no folder ", draws_dir, ": the draw of each model is not checked")
        return(invisible(FALSE))
    }
    for (file in json) {
        meta <- tryCatch(
            jsonlite::read_json(file),
            error = function(e) list(), warning = function(w) list()
        )
        draw <- NA_character_
        if (length(meta$experiment) == 1L && length(meta$round) == 1L) {
            draw <- file.path(
                draws_dir, paste0("experiment-", as.integer(meta$experiment)),
                sprintf("round_%02d.csv", as.integer(meta$round))
            )
        }
        current <- if (!is.na(draw) && file.exists(draw)) unname(tools::md5sum(draw))
        if (is.null(current) || !identical(meta$draw_md5, current)) {
            stop(
                "the model ", file, " was not trained on the current draw file ", draw,
                ": train it again with train_models.R", call. = FALSE
            )
        }
    }
    invisible(TRUE)
}
# The md5 of the pinned encoder of each method, fetched as train_models.R does;
# stops if an encoder with the pinned sha256 cannot be had
pinned_encoder_md5 <- function(methods, dir) {
    md5 <- character()
    for (method in methods) {
        file <- encoder_files(dir, method)$rds
        if (!hf_fetch_encoder(file, encoder_sha256[[method]])) {
            stop(
                "no encoder ", file, " with the sha256 pinned in ", encoders_repo,
                " at ", encoders_revision, call. = FALSE
            )
        }
        md5[[method]] <- unname(tools::md5sum(file))
    }
    md5
}
# Stops, naming the first model of an encoder whose metadata do not name the
# md5 of the pinned encoder, also a model predicted before
check_encoder_md5 <- function(json, method, pinned_md5) {
    for (i in which(method %in% names(pinned_md5))) {
        meta <- tryCatch(
            jsonlite::read_json(json[[i]]),
            error = function(e) list(), warning = function(w) list()
        )
        if (!identical(meta$encoder_md5, pinned_md5[[method[[i]]]])) {
            stop(
                "the model ", json[[i]], " of ", method[[i]],
                " was trained on another encoder than the pinned one: ",
                "train it again with train_models.R", call. = FALSE
            )
        }
    }
    invisible(TRUE)
}
# Paths of the encoder of a method and of its metadata
encoder_files <- function(dir, method) {
    name <- file.path(dir, paste0("ssl_", method, "_tcnn_model_2017_2024"))
    list(rds = paste0(name, ".rds"), json = paste0(name, ".json"))
}
# The predictions are written in the order of the points, so an input in
# another order would score each point with the class of another one
same_points <- function(x, points) {
    if (!identical(as.character(x$id), as.character(points$id))) {
        stop("the input has not the evaluation points in their order", call. = FALSE)
    }
    x
}
# The saved models are the .json files, which train_models.R renames after
# the .rds; a .json.tmp left by a stopped save does not match; the encoder md5
# is NA for a method without encoder
list_models <- function(dir) {
    json <- list.files(dir, pattern = "\\.json$", recursive = TRUE, full.names = TRUE)
    if (length(json) == 0L) {
        stop("no saved model in ", dir, call. = FALSE)
    }
    meta <- lapply(json, jsonlite::read_json)
    models <- data.frame(
        experiment = vapply(meta, function(m) as.integer(m$experiment), integer(1L)),
        round = vapply(meta, function(m) as.integer(m$round), integer(1L)),
        percent = vapply(meta, function(m) as.integer(m$percent), integer(1L)),
        method = vapply(meta, function(m) as.character(m$method), character(1L)),
        model_md5 = vapply(meta, function(m) as.character(m$model_md5), character(1L)),
        encoder_md5 = vapply(meta, function(m) {
            if (is.null(m$encoder_md5)) NA_character_ else as.character(m$encoder_md5)
        }, character(1L)),
        rds = sub("\\.json$", ".rds", json),
        stringsAsFactors = FALSE
    )
    models <- models[
        order(models$experiment, models$round, models$percent, models$method), ,
        drop = FALSE
    ]
    rownames(models) <- NULL
    models
}
# Path of the predictions of each model (vectorised)
prediction_file <- function(dir, model) {
    sprintf(
        "%s/experiment-%d/round-%02d/experiment_%d_round_%02d_%s_p%03d_pred.parquet",
        dir, model$experiment, model$round,
        model$experiment, model$round, model$method, model$percent
    )
}
# A prediction is current when it names the md5 of the model it came from
is_current <- function(file, model_md5) {
    vapply(seq_along(file), function(i) {
        if (!file.exists(file[[i]])) {
            return(FALSE)
        }
        saved <- tryCatch(
            arrow::read_parquet(file[[i]], col_select = "model_md5")$model_md5[[1L]],
            error = function(e) NA_character_
        )
        identical(as.character(saved), as.character(model_md5[[i]]))
    }, logical(1L))
}
# Temporary name and rename, so a stopped run leaves no partial file
write_predictions <- function(classified, points, model, file) {
    predicted <- vapply(
        classified[["predicted"]], function(p) as.character(p[["class"]][[1L]]), character(1L)
    )
    if (length(predicted) != nrow(points) || anyNA(predicted)) {
        stop("the prediction has not one class per point", call. = FALSE)
    }
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(file, ".tmp")
    arrow::write_parquet(
        data.frame(
            experiment = model$experiment, round = model$round,
            percent = model$percent, method = model$method,
            model = model$rds, model_md5 = model$model_md5,
            id = points$id, predicted = predicted,
            stringsAsFactors = FALSE
        ),
        tmp
    )
    file.rename(tmp, file)
    invisible(file)
}
check_sits()
#
# 1. Read the evaluation points from Hugging Face; the two embeddings must
#    have the points of the series in their order
#
series <- sits_from_hf(repo = dataset_repo, file = series_file, type = "dataset")
vectors <- lapply(vectors_files, function(file) {
    points <- sits_from_hf(repo = dataset_repo, file = file, type = "dataset")
    same_points(points, series)
})
#
# 2. List the models whose prediction is not current; with no saved model in
#    the local folder, or with the descriptor saved by an earlier download, the
#    metadata are completed from the model repository
#
no_model <- length(list.files(models_dir, pattern = "\\.json$", recursive = TRUE)) == 0L
if (no_model || file.exists(file.path(models_dir, "files.csv"))) {
    hf_fetch_model_metadata(models_dir)
}
models <- list_models(models_dir)
# a model of another seed scheme or of another draw stops the run before any
# prediction; without a draws folder the draw cannot be checked
json <- sub("\\.rds$", ".json", models$rds)
check_seeds(json, train_seed, round_seeds(train_seed, n_rounds))
check_draw_md5(json, draws_dir)
files <- prediction_file(predictions_dir, models)
todo <- !is_current(files, models$model_md5)
message(sprintf("%d of %d models have a current prediction", sum(!todo), nrow(models)))
#
# 3. Check every model of an encoder against the pinned encoder, also those
#    predicted before, so no prediction of another encoder is scored
#
pinned_md5 <- pinned_encoder_md5(intersect(encoder_methods, models$method), encoders_dir)
check_encoder_md5(json, models$method, pinned_md5)
#
# 4. Build the input of each method once, and predict its models; a model
#    file that the local folder lacks is downloaded
#
for (i in which(todo & !file.exists(models$rds))) {
    hf_fetch(models$rds[[i]], models_dir, models_prefix)
    if (!identical(unname(tools::md5sum(models$rds[[i]])), models$model_md5[[i]])) {
        unlink(models$rds[[i]])
        stop(
            "the model ", models$rds[[i]], " is missing or not the one its metadata name",
            call. = FALSE
        )
    }
}
for (method in unique(models$method[todo])) {
    started <- Sys.time()
    encoder_file <- encoder_files(encoders_dir, method)$rds
    if (method %in% series_methods) {
        input <- sits_select(series, bands = bands6)
    } else if (method %in% encoder_methods) {
        encoder <- readRDS(encoder_file)
        input <- sits_encode(series, encoder = encoder, gpu_memory = 80, batch_size = 1000 * 1000)
        input <- same_points(input, series)
    } else if (method %in% names(vectors)) {
        input <- vectors[[method]]
    } else {
        stop("unknown method ", method, call. = FALSE)
    }
    message(sprintf(
        "%s: input built in %.0f s", method,
        as.numeric(difftime(Sys.time(), started, units = "secs"))
    ))
    for (i in which(todo & models$method == method)) {
        started <- Sys.time()
        classified <- sits_classify(
            input, ml_model = readRDS(models$rds[[i]]),
            gpu_memory = 80, batch_size = 1000 * 1000, progress = FALSE
        )
        write_predictions(classified, series, models[i, ], files[[i]])
        message(sprintf(
            "experiment %d round %d %s %d%%: predicted in %.0f s",
            models$experiment[[i]], models$round[[i]], method, models$percent[[i]],
            as.numeric(difftime(Sys.time(), started, units = "secs"))
        ))
    }
}
