# Classes of the interpreter of the TerraClass points, in the classes of the models
.sbsr_reference_map <- c(
    Pastagem = "Pasture", A_Temp1ciclo = "Annual_Crop",
    A_TempMciclo = "Annual_Crop", A_Perene = "Perennial_Crop",
    A_SemiPerene = "Sugarcane", Silvicultura = "Silviculture"
)
.sbsr_natural_classes <- c(
    "Cerradao", "Cerrado", "Open_Cerrado", "Mangrove", "Nat_NonVeg"
)
# Reference classes that no model knows, and VS, which has no single class
.sbsr_reference_out <- c(
    "VS", "Urbanizada", "Mineracao", "OuUsos", "OuAreasEdi",
    "SemCondAvaliacao", "0"
)

#' @title Reference class of the evaluation points
#' @name sbsr_reference_class
#' @description Converts the reference class of each evaluation point to the
#' classes of the models. A natural class is kept as it is.
#' @param class_reference Reference class of each point.
#' @return The class of each point, and `NA` for a point left out of the
#' macro F1 (secondary vegetation, VS, and the classes no model knows).
sbsr_reference_class <- function(class_reference) {
    known <- c(
        names(.sbsr_reference_map), .sbsr_natural_classes, .sbsr_reference_out
    )
    unknown <- setdiff(class_reference, known)
    if (length(unknown) > 0) {
        stop("reference classes outside the mapping: ", toString(unknown))
    }
    reference <- ifelse(
        class_reference %in% .sbsr_natural_classes,
        class_reference,
        unname(.sbsr_reference_map[class_reference])
    )
    reference[class_reference %in% .sbsr_reference_out] <- NA
    reference
}

#' @title Path of the predictions of a model
#' @name sbsr_prediction_file
#' @description The file with the class a model predicted for each
#' evaluation point.
#' @param dir Folder of the predictions.
#' @param model One row of the evaluation summary, with `experiment`,
#' `round`, `method` and `percent`.
#' @return The path of the parquet file.
sbsr_prediction_file <- function(dir, model) {
    sprintf(
        "%s/experiment-%d/round-%02d/experiment_%d_round_%02d_%s_p%03d_pred.parquet",
        dir, model$experiment, model$round,
        model$experiment, model$round, model$method, model$percent
    )
}

#' @title Read the predictions of the models
#' @name sbsr_read_predictions
#' @description Reads the class each model predicted for each evaluation
#' point. Stops if a file is not in the order of the points.
#' @param evaluation Evaluation summary with one row per model.
#' @param dir Folder of the predictions.
#' @param ids Identifiers of the evaluation points, in their order.
#' @return A character matrix with one row per point and one column per
#' model, in the order of `evaluation`.
sbsr_read_predictions <- function(evaluation, dir, ids) {
    read_one <- function(i) {
        p <- arrow::read_parquet(sbsr_prediction_file(dir, evaluation[i, ]))
        if (!identical(as.character(p$id), as.character(ids))) {
            stop("the predictions are not in the order of the points")
        }
        as.character(p$predicted)
    }
    vapply(seq_len(nrow(evaluation)), read_one, character(length(ids)))
}

#' @title Macro F1 of many models at once
#' @name sbsr_macro_f1
#' @description Mean of the F1 of the classes of the reference. Each column
#' of `weights` counts each point a number of times, so one call gives the
#' macro F1 of every model in every resample of the points.
#' @param pred Character matrix of predictions, one column per model.
#' @param reference Reference class of each point.
#' @param weights Matrix with one row per point and one column per resample;
#' by default each point counts once.
#' @return A matrix with one row per model and one column per resample.
sbsr_macro_f1 <- function(pred, reference, weights = NULL) {
    if (is.null(weights)) {
        weights <- matrix(1, length(reference), 1L)
    }
    classes <- sort(unique(reference), method = "radix")
    total <- matrix(0, ncol(pred), ncol(weights))
    for (k in classes) {
        total <- total + .sbsr_class_f1(pred, reference, k, weights)
    }
    total / length(classes)
}

# F1 of class k for every model (rows) and resample (columns); a class
# predicted but absent from the reference only counts as an error
.sbsr_class_f1 <- function(pred, reference, k, weights) {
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

#' @title Resamples of the evaluation points within their strata
#' @name sbsr_stratum_resamples
#' @description Draws the points of each stratum again, with replacement, so
#' every resample keeps the size of every stratum.
#' @param stratum Stratum of each point.
#' @param n_resamples Number of resamples.
#' @return A matrix with one row per point and one column per resample: the
#' number of times the point was drawn.
sbsr_stratum_resamples <- function(stratum, n_resamples) {
    by_stratum <- split(seq_along(stratum), stratum)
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

#' @title Bootstrap intervals of the comparisons of the paper
#' @name sbsr_bootstrap_contrasts
#' @description Paired bootstrap of the macro F1 over the evaluation points,
#' within stratum, and over the rounds. Every model shares each resample of
#' the points, and the methods of an experiment share each resample of the
#' rounds, so models that predict alike differ by exactly zero. The contrasts
#' are the drop of each method from experiment 1 to 2, and each pair of
#' embeddings in experiment 2, per fraction. Call `set.seed()` before it.
#' The intervals do not hold errors in the labels of the points, and there is
#' no correction for the number of comparisons.
#' @param evaluation Evaluation summary with one row per model: `experiment`,
#' `round`, `percent`, `method` and `macro_f1`.
#' @param pred Predictions, from `sbsr_read_predictions()`.
#' @param reference Reference class of each point.
#' @param stratum Stratum of each point.
#' @param n_resamples Number of resamples.
#' @param embeddings Methods compared in pairs in experiment 2.
#' @return A data frame with one row per contrast and fraction: `kind`,
#' `contrast`, `percent`, `estimate`, the 95% interval with the points
#' resampled (`points_lo`, `points_hi`) and with the points and the rounds
#' resampled (`both_lo`, `both_hi`), and if each interval excludes zero
#' (`points_clear`, `both_clear`).
sbsr_bootstrap_contrasts <- function(evaluation, pred, reference, stratum,
                                     n_resamples, embeddings) {
    exact <- sbsr_macro_f1(pred, reference)[, 1]
    # the predictions must give the numbers of the paper
    gap <- max(abs(exact - evaluation$macro_f1))
    if (gap > 1e-9) {
        stop("the predictions differ from the summary by ", signif(gap, 3))
    }
    resampled <- sbsr_macro_f1(
        pred, reference, sbsr_stratum_resamples(stratum, n_resamples)
    )
    n_rounds <- length(unique(evaluation$round))
    draw_rounds <- function() {
        matrix(
            sample.int(n_rounds, n_rounds * n_resamples, replace = TRUE),
            n_rounds, n_resamples
        )
    }
    rounds <- list(`1` = draw_rounds(), `2` = draw_rounds())
    # mean macro F1 of one experiment, method and fraction, in every resample
    cell <- function(experiment, method, percent) {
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
                numeric(1)
            )
        )
    }
    contrast <- function(kind, label, percent, a, z) {
        p95 <- stats::quantile(
            a$points - z$points, c(0.025, 0.975), names = FALSE
        )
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
    do.call(rbind, out)
}
