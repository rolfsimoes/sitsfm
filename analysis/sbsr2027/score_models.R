# Score the models of the SBSR 2027 paper at the evaluation points of 2018
# from their predictions, and write the bootstrap intervals of the
# comparisons of the paper
#
library(sits)
source("analysis/sbsr2027/dataset.R", local = TRUE)
#
# Evaluation points, folders of the results, resamples, seed, and the
# methods compared in pairs
#
results_dir <- "./data/results/sbsr2027"
models_dir <- file.path(results_dir, "models")
predictions_dir <- file.path(results_dir, "predictions")
draws_dir <- file.path(results_dir, "draws")
encoders_dir <- "./data/results/sbsr2027/encoders"
encoder_methods <- c("btwins", "vicreg", "lejepa")
# 20,000 resamples put the error of a 95% bound near 0.0002 for an
# interval 0.04 wide, a third of the error with 2,000
n_resamples <- 20000
seed <- 2018
# levels of the intervals: 95% and 90%, and the Bonferroni levels of a claim
# picked out of up to 9 contrasts, 1 - 0.05 / k and 1 - 0.10 / k
interval_levels <- unique(1 - as.vector(outer(c(0.05, 0.10), 1:9, "/")))
# the seed and the number of rounds of the training, which every model names
train_seed <- 27072017L
n_rounds <- 30L
# models of the paper: 2 experiments, 30 rounds, 9 fractions, 7 methods; a
# folder with fewer, as one the download left unfinished, is not scored
n_expected <- 3780L
embeddings <- c("tessera_unit_y", "ae_centre_y", "btwins", "vicreg", "lejepa")
compared_methods <- c(embeddings, "ts_tempcnn6", "ts_mlp6")
#
# Functions of this script
#
# F1 of class k for every model (rows) and resample (columns); a class
# predicted but absent from the reference only counts as an error
class_f1 <- function(pred, reference, k, weights) {
    predicted_k <- t(pred == k)
    storage.mode(predicted_k) <- "double"
    in_k <- reference == k
    n_predicted <- predicted_k %*% weights
    n_correct <- predicted_k[, in_k, drop = FALSE] %*%
        weights[in_k, , drop = FALSE]
    n_reference <- matrix(
        colSums(weights[in_k, , drop = FALSE]),
        ncol(pred), ncol(weights),
        byrow = TRUE
    )
    2 * n_correct / (n_predicted + n_reference)
}
# Mean F1 of the classes of the reference for many models at once; each
# column of `weights` is a resample, so one call scores every resample
macro_f1 <- function(pred, reference, weights = NULL) {
    if (is.null(weights)) {
        weights <- matrix(1, length(reference), 1L)
    }
    classes <- sort(unique(reference), method = "radix")
    total <- matrix(0, ncol(pred), ncol(weights))
    for (k in classes) {
        total <- total + class_f1(pred, reference, k, weights)
    }
    total / length(classes)
}
# F1 of the classes weighted by their number of reference points
weighted_f1 <- function(pred, reference) {
    weights <- matrix(1, length(reference), 1L)
    total <- numeric(ncol(pred))
    for (k in sort(unique(reference), method = "radix")) {
        total <- total + sum(reference == k) * class_f1(pred, reference, k, weights)[, 1L]
    }
    unname(total / length(reference))
}
# One row per model; `pred` has one column per model, in the order of `models`
score <- function(models, pred, reference) {
    n_correct <- as.integer(colSums(pred == reference))
    out <- data.frame(
        models[c("experiment", "round", "percent", "method")],
        n_points = rep(length(reference), ncol(pred)),
        n_correct = n_correct,
        accuracy = n_correct / length(reference),
        macro_f1 = unname(macro_f1(pred, reference)[, 1L]),
        weighted_f1 = weighted_f1(pred, reference)
    )
    rownames(out) <- NULL
    out
}
# Draw the points of each stratum again, so every resample keeps the size of
# every stratum; the result counts how many times each point was drawn
stratum_resamples <- function(stratum, n_resamples) {
    # strata in the radix order of their names, the same in every locale
    strata <- factor(stratum, levels = sort(unique(stratum), method = "radix"))
    by_stratum <- split(seq_along(stratum), strata)
    draw <- function(i) {
        counts <- integer(length(stratum))
        for (rows in by_stratum) {
            drawn <- rows[sample.int(length(rows), length(rows), replace = TRUE)]
            counts <- counts + tabulate(drawn, length(stratum))
        }
        as.double(counts)
    }
    vapply(seq_len(n_resamples), draw, numeric(length(stratum)))
}
# The mean macro F1 of a cell (experiment, method, fraction) over its rounds,
# exactly and in each resample; call set.seed() before, the draws keep an order
bootstrap_cells <- function(evaluation, pred, reference, stratum, n_resamples) {
    exact <- macro_f1(pred, reference)[, 1L]
    resampled <- macro_f1(pred, reference, stratum_resamples(stratum, n_resamples))
    n_rounds <- length(unique(evaluation$round))
    draw_rounds <- function() {
        matrix(
            sample.int(n_rounds, n_rounds * n_resamples, replace = TRUE),
            n_rounds, n_resamples
        )
    }
    rounds <- list(`1` = draw_rounds(), `2` = draw_rounds())
    # mean macro F1 of one experiment, method and fraction, in every resample;
    # kept, since one cell enters many contrasts
    cells <- new.env()
    cell <- function(experiment, method, percent) {
        key <- paste(experiment, method, percent)
        if (is.null(cells[[key]])) {
            cells[[key]] <- new_cell(experiment, method, percent)
        }
        cells[[key]]
    }
    new_cell <- function(experiment, method, percent) {
        rows <- which(
            evaluation$experiment == experiment &
                evaluation$method == method & evaluation$percent == percent
        )
        rows <- rows[order(evaluation$round[rows])]
        x <- resampled[rows, , drop = FALSE]
        pick <- rounds[[as.character(experiment)]]
        list(
            exact = mean(exact[rows]),
            points = colMeans(x),
            both = vapply(
                seq_len(n_resamples),
                function(i) mean(x[pick[, i], i]),
                numeric(1L)
            )
        )
    }
    cell
}
# Models share each resample, so models that predict alike differ by exactly
# zero; call set.seed() before this function.
bootstrap_contrasts <- function(evaluation, pred, reference, stratum,
                                n_resamples, embeddings, methods) {
    cell <- bootstrap_cells(evaluation, pred, reference, stratum, n_resamples)
    contrast_table(cell, evaluation, embeddings, methods)
}
# The comparisons of the paper at 95%, from the cells of one set of resamples
contrast_table <- function(cell, evaluation, embeddings, methods) {
    contrast <- function(kind, label, percent, a, z) {
        p95 <- stats::quantile(a$points - z$points, c(0.025, 0.975), names = FALSE)
        b95 <- stats::quantile(a$both - z$both, c(0.025, 0.975), names = FALSE)
        data.frame(
            kind = kind, contrast = label, percent = percent,
            estimate = a$exact - z$exact,
            points_lo = p95[1], points_hi = p95[2],
            both_lo = b95[1], both_hi = b95[2],
            points_clear = p95[1] > 0 | p95[2] < 0,
            both_clear = b95[1] > 0 | b95[2] < 0
        )
    }
    # the drop of a method, as a cell, so two drops make a contrast
    drop_cell <- function(method, percent) {
        Map(`-`, cell(1L, method, percent), cell(2L, method, percent))
    }
    percents <- sort(unique(evaluation$percent))
    out <- list()
    for (method in unique(evaluation$method)) {
        for (p in percents) {
            out[[length(out) + 1L]] <- contrast(
                "drop", method, p, cell(1L, method, p), cell(2L, method, p)
            )
        }
    }
    if (length(embeddings) > 1L) {
        for (pair in utils::combn(embeddings, 2L, simplify = FALSE)) {
            label <- paste(pair, collapse = " - ")
            for (p in percents) {
                out[[length(out) + 1L]] <- contrast(
                    "experiment2", label, p,
                    cell(2L, pair[1], p), cell(2L, pair[2], p)
                )
            }
        }
    }
    pairs <- if (length(methods) > 1L) utils::combn(methods, 2L, simplify = FALSE) else list()
    for (pair in pairs) {
        label <- paste(pair, collapse = " - ")
        for (p in percents) {
            out[[length(out) + 1L]] <- contrast(
                "experiment1", label, p, cell(1L, pair[1], p), cell(1L, pair[2], p)
            )
        }
    }
    for (pair in pairs) {
        label <- paste(pair, collapse = " - ")
        for (p in percents) {
            out[[length(out) + 1L]] <- contrast(
                "drop_difference", label, p, drop_cell(pair[1], p), drop_cell(pair[2], p)
            )
        }
    }
    do.call(rbind, out)
}
# The bounds of a cell or a contrast at every level, from its resamples
interval_rows <- function(kind, label, percent, percent_base, value, levels) {
    probs <- as.vector(rbind((1 - levels) / 2, (1 + levels) / 2))
    bounds <- stats::quantile(value$both, probs, names = FALSE)
    data.frame(
        kind = kind, contrast = label, percent = percent, percent_base = percent_base,
        level = levels, estimate = value$exact,
        lo = bounds[c(TRUE, FALSE)], hi = bounds[c(FALSE, TRUE)]
    )
}
# Every comparison of the five kinds at every level: cells, fractions, methods
# and experiments, and the differences of gains and of drops
interval_table <- function(cell, evaluation, methods, levels) {
    percents <- sort(unique(evaluation$percent))
    pairs <- if (length(methods) > 1L) utils::combn(methods, 2L, simplify = FALSE) else list()
    steps <- if (length(percents) > 1L) utils::combn(percents, 2L, simplify = FALSE) else list()
    out <- list()
    add <- function(kind, label, percent, percent_base, value) {
        out[[length(out) + 1L]] <<- interval_rows(
            kind, label, percent, percent_base, value, levels
        )
    }
    gain <- function(e, method, step) {
        Map(`-`, cell(e, method, step[2]), cell(e, method, step[1]))
    }
    drop <- function(method, p) Map(`-`, cell(1L, method, p), cell(2L, method, p))
    for (e in 1:2) {
        for (method in methods) {
            for (p in percents) {
                add(paste0("cell", e), method, p, NA_integer_, cell(e, method, p))
            }
        }
        for (method in methods) {
            for (step in steps) {
                add(paste0("fraction", e), method, step[2], step[1], gain(e, method, step))
            }
        }
        for (pair in pairs) {
            label <- paste(pair, collapse = " - ")
            for (p in percents) {
                add(paste0("experiment", e), label, p, NA_integer_,
                    Map(`-`, cell(e, pair[1], p), cell(e, pair[2], p)))
            }
        }
        for (pair in pairs) {
            label <- paste(pair, collapse = " - ")
            for (step in steps) {
                add(paste0("gain_difference", e), label, step[2], step[1],
                    Map(`-`, gain(e, pair[1], step), gain(e, pair[2], step)))
            }
        }
    }
    for (method in methods) {
        for (p in percents) add("drop", method, p, NA_integer_, drop(method, p))
    }
    for (pair in pairs) {
        label <- paste(pair, collapse = " - ")
        for (p in percents) {
            add("drop_difference", label, p, NA_integer_,
                Map(`-`, drop(pair[1], p), drop(pair[2], p)))
        }
    }
    out <- do.call(rbind, out)
    rownames(out) <- NULL
    out
}
# Read every prediction, in the order of the points; stops if a prediction is
# not of the current model or a saved model has none
read_predictions <- function(predictions_dir, models_dir, ids) {
    files <- list.files(
        predictions_dir, pattern = "_pred\\.parquet$", recursive = TRUE, full.names = TRUE
    )
    if (length(files) == 0L) {
        stop("no prediction in ", predictions_dir, call. = FALSE)
    }
    one <- lapply(files, arrow::read_parquet)
    models <- do.call(rbind, lapply(one, function(p) {
        data.frame(
            experiment = as.integer(p$experiment[[1L]]), round = as.integer(p$round[[1L]]),
            percent = as.integer(p$percent[[1L]]), method = as.character(p$method[[1L]]),
            model = as.character(p$model[[1L]]), model_md5 = as.character(p$model_md5[[1L]]),
            stringsAsFactors = FALSE
        )
    }))
    for (p in one) {
        if (!identical(as.character(p$id), as.character(ids))) {
            stop("the predictions are not in the order of the points", call. = FALSE)
        }
    }
    current <- vapply(seq_len(nrow(models)), function(i) {
        file.exists(models$model[[i]]) &&
            identical(unname(tools::md5sum(models$model[[i]])), models$model_md5[[i]])
    }, logical(1L))
    if (!all(current)) {
        stop("a prediction is not current: its model was trained again", call. = FALSE)
    }
    n_models <- length(list.files(models_dir, pattern = "\\.rds$", recursive = TRUE))
    if (n_models != length(files)) {
        stop("a model has no prediction", call. = FALSE)
    }
    pred <- vapply(one, function(p) as.character(p$predicted), character(length(ids)))
    rows <- order(models$experiment, models$round, models$percent, models$method)
    models <- models[rows, , drop = FALSE]
    rownames(models) <- NULL
    list(models = models, pred = pred[, rows, drop = FALSE])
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
# Temporary name and rename, so a stopped run leaves no partial file
write_csv <- function(x, file) {
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(file, ".tmp")
    utils::write.csv(x, tmp, row.names = FALSE)
    file.rename(tmp, file)
    invisible(file)
}
#
# 1. Read the evaluation points: reference class and stratum
#
series <- sits_from_hf(repo = dataset_repo, file = series_file, type = "dataset")
reference <- as.character(series$label)
#
# 2. Read the predictions of the models, and write the summary
#
read <- read_predictions(predictions_dir, models_dir, series$id)
# a model of another seed scheme, of another draw or of another encoder than
# the pinned one is not scored; without a draws folder the draw is not checked
json <- sub("\\.rds$", ".json", read$models$model)
check_seeds(json, train_seed, round_seeds(train_seed, n_rounds))
check_draw_md5(json, draws_dir)
pinned_md5 <- pinned_encoder_md5(intersect(encoder_methods, read$models$method), encoders_dir)
check_encoder_md5(json, read$models$method, pinned_md5)
if (nrow(read$models) != n_expected) {
    stop(sprintf(
        "%d models have a prediction, the paper has %d", nrow(read$models), n_expected
    ), call. = FALSE)
}
evaluation <- score(read$models, read$pred, reference)
write_csv(evaluation, file.path(results_dir, "accuracy_evaluation_2018.csv"))
#
# 3. Resample the points within their strata and the rounds, write the
#    contrasts at 95% and every comparison at every level, and print the
#    contrasts whose 95% interval excludes zero
#
set.seed(seed)
cell <- bootstrap_cells(
    evaluation, read$pred, reference, as.character(series$stratum), n_resamples
)
contrasts <- contrast_table(cell, evaluation, embeddings, compared_methods)
write_csv(contrasts, file.path(results_dir, "bootstrap_contrasts.csv"))
intervals <- interval_table(
    cell, evaluation, intersect(compared_methods, evaluation$method), interval_levels
)
write_csv(intervals, file.path(results_dir, "bootstrap_intervals.csv"))
print(contrasts[contrasts$both_clear, c("kind", "contrast", "percent", "estimate")])
