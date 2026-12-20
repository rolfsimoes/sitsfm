# Predict the evaluation points of 2018 with the models of the SBSR 2027
# paper; score_models.R scores the predictions
#
library(sits)
source("analysis/sbsr2027/dataset.R", local = TRUE)
#
# Evaluation points on Hugging Face, folders of the models and the
# predictions, and the methods
#
models_dir <- "./data/results/sbsr2027/models"
encoders_dir <- "./data/results/sbsr2027/encoders"
predictions_dir <- "./data/results/sbsr2027/predictions"
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
series_methods <- c("ts_mlp6", "ts_tempcnn6")
encoder_methods <- c("btwins", "vicreg", "lejepa")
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
files <- prediction_file(predictions_dir, models)
todo <- !is_current(files, models$model_md5)
message(sprintf("%d of %d models have a current prediction", sum(!todo), nrow(models)))
#
# 3. Build the input of each method once, and predict its models; a model
#    file or an encoder that the local folder lacks is downloaded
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
# a model trained on another encoder would be predicted on a wrong input, so
# every encoder is checked before any prediction is written
for (method in intersect(encoder_methods, models$method[todo])) {
    checked <- hf_fetch_encoder(encoder_files(encoders_dir, method), encoders_dir)
    encoder_file <- encoder_files(encoders_dir, method)$rds
    saved_md5 <- unname(tools::md5sum(encoder_file))
    if (!checked || is.na(saved_md5)) {
        stop("no encoder ", encoder_file, ": run pretrain_encoders.R first", call. = FALSE)
    }
    trained_on <- models$encoder_md5[todo & models$method == method]
    if (anyNA(trained_on) || any(trained_on != saved_md5)) {
        stop(
            "a model of ", method, " was trained on another encoder than ",
            encoder_file, call. = FALSE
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
