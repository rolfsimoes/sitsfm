# Bands of the AlphaEarth and TESSERA vectors of the evaluation points
.sbsr_ae_bands <- sprintf("A%02d", 0:63)
.sbsr_tessera_bands <- sprintf("T%03d", 0:127)

#' @title Points a model predicted right
#' @name sbsr_point_correct
#' @description A point is right when the model predicts its reference
#' class, in the classes of the models. A point the interpreter called VS,
#' secondary vegetation, is right for any natural class, since TerraClass
#' counts mangroves and natural non-vegetated areas as natural too.
#' @param predicted Class predicted at each point.
#' @param class_reference Reference class of each point, as in the
#' evaluation points.
#' @return `TRUE` or `FALSE` per point, and `NA` for a point left out
#' (a class that no model knows).
sbsr_point_correct <- function(predicted, class_reference) {
    predicted <- as.character(predicted)
    class_reference <- as.character(class_reference)
    stopifnot(length(predicted) == length(class_reference), !anyNA(predicted))
    correct <- predicted == sbsr_reference_class(class_reference)
    vs <- class_reference == "VS"
    correct[vs] <- predicted[vs] %in% .sbsr_natural_classes
    correct
}

#' @title Stratified overall accuracy
#' @name sbsr_stratified_accuracy
#' @description Share of points right in each stratum, weighted by the
#' mapped area of the stratum. A stratum with no point kept drops out and
#' the other weights sum to 1.
#' @param correct Result of `sbsr_point_correct()`.
#' @param stratum Stratum of each point (its map class).
#' @param area Mapped area of each stratum, named by stratum.
#' @return The stratified accuracy. Stops if a stratum with points has no
#' area.
sbsr_stratified_accuracy <- function(correct, stratum, area) {
    kept <- !is.na(correct)
    missing <- setdiff(stratum[kept], names(area))
    if (length(missing) > 0) {
        stop("strata without area: ", toString(missing), call. = FALSE)
    }
    p <- tapply(correct[kept], stratum[kept], mean)
    w <- area[names(p)] / sum(area[names(p)])
    sum(w * p)
}

#' @title Weighted F1 of many models at once
#' @name sbsr_weighted_f1
#' @description Mean of the F1 of the classes of the reference, weighted by
#' the number of reference points of each class.
#' @param pred Character matrix of predictions, one column per model.
#' @param reference Reference class of each point.
#' @return The weighted F1 of each model.
sbsr_weighted_f1 <- function(pred, reference) {
    weights <- matrix(1, length(reference), 1L)
    total <- numeric(ncol(pred))
    for (k in sort(unique(reference), method = "radix")) {
        f1 <- .sbsr_class_f1(pred, reference, k, weights)[, 1L]
        total <- total + sum(reference == k) * f1
    }
    unname(total / length(reference))
}

#' @title Accuracy of the models at the evaluation points
#' @name sbsr_evaluation
#' @description Accuracy over the points kept, stratified accuracy with the
#' map classes as strata, and macro and weighted F1. The F1 also leaves out
#' the points the interpreter called VS, since they have no single class.
#' @param tasks Models, one row each, with `experiment`, `round`, `percent`
#' and `method`.
#' @param pred Predictions, from `sbsr_read_predictions()`.
#' @param points Evaluation points of one label year, with `label_year`,
#' `class_map` and `class_reference`.
#' @param areas Mapped areas, with `year`, `class_map` and `area_km2`.
#' @return A data frame with one row per model: the columns of `tasks`,
#' `label_year`, `n_points`, `n_correct`, `accuracy`,
#' `accuracy_stratified`, `macro_f1` and `weighted_f1`.
sbsr_evaluation <- function(tasks, pred, points, areas) {
    year <- unique(points$label_year)
    if (length(year) != 1L) {
        stop("the points are not of one label year", call. = FALSE)
    }
    areas <- areas[areas$year == year, ]
    area <- stats::setNames(areas$area_km2, trimws(areas$class_map))
    if (anyDuplicated(names(area)) || anyNA(area) || any(area <= 0)) {
        stop("a class repeats in the areas, or an area is missing or not positive")
    }
    rows <- lapply(seq_len(ncol(pred)), function(j) {
        correct <- sbsr_point_correct(pred[, j], points$class_reference)
        data.frame(
            n_points = sum(!is.na(correct)),
            n_correct = sum(correct, na.rm = TRUE),
            accuracy = mean(correct, na.rm = TRUE),
            accuracy_stratified = sbsr_stratified_accuracy(correct, points$class_map, area)
        )
    })
    reference <- sbsr_reference_class(points$class_reference)
    in_f1 <- !is.na(reference)
    out <- data.frame(
        tasks[c("experiment", "round", "percent", "method")],
        label_year = year,
        do.call(rbind, rows),
        macro_f1 = sbsr_macro_f1(pred[in_f1, , drop = FALSE], reference[in_f1])[, 1L],
        weighted_f1 = sbsr_weighted_f1(pred[in_f1, , drop = FALSE], reference[in_f1])
    )
    rownames(out) <- NULL
    out
}

#' @title Models to predict
#' @name sbsr_to_predict
#' @description The models whose metadata are saved and that have no
#' predictions, or were trained again after their predictions. The
#' metadata are written after the model, so they mark a whole model.
#' @param tasks Tasks, from `sbsr_tasks()`.
#' @param models_dir Folder of the models.
#' @param predictions_dir Folder of the predictions.
#' @return The rows of `tasks` to predict.
sbsr_to_predict <- function(tasks, models_dir, predictions_dir) {
    saved <- sbsr_model_files(models_dir, tasks)$json
    predicted <- sbsr_prediction_file(predictions_dir, tasks)
    todo <- file.exists(saved) &
        (!file.exists(predicted) | file.mtime(saved) > file.mtime(predicted))
    tasks[todo %in% TRUE, , drop = FALSE]
}

#' @title Check that an input has the evaluation points in their order
#' @name sbsr_check_points
#' @description The predictions are written in the order of the points, so
#' an input in another order would score each point with the class of
#' another one. Coordinates come by two routes, so they agree within 1e-6.
#' @param x Input of a method: series or vectors as `sits` samples.
#' @param points Evaluation points.
#' @return `x`, or an error.
sbsr_check_points <- function(x, points) {
    problem <- if (nrow(x) != nrow(points)) {
        "another number of points"
    } else if (!identical(unname(as.character(x$label)), as.character(points$class_reference))) {
        "other labels or another order"
    } else if (max(abs(c(x$longitude - points$longitude, x$latitude - points$latitude))) >= 1e-6) {
        "other coordinates or another order"
    } else if (!identical(
        as.integer(format(as.Date(x$end_date), "%Y")), as.integer(points$label_year)
    )) {
        "end years are not the label years"
    }
    if (!is.null(problem)) {
        stop("the input does not have the points: ", problem, call. = FALSE)
    }
    x
}

#' @title Vectors of the evaluation points as samples
#' @name sbsr_vector_samples
#' @description The AlphaEarth or TESSERA vector of each point as `sits`
#' samples, as the training read them: one date, 1 January of the label
#' year. A point with no data gets a zero vector, and TESSERA is divided by
#' its length.
#' @param method `ae_centre_y` or `tessera_unit_y`.
#' @param table Vectors, one row per point in the order of the points, with
#' `label_year`, `id`, the status (`ae_status` or `status`) and the bands.
#' @param points Evaluation points.
#' @return A `sits` tibble with one row per point.
sbsr_vector_samples <- function(method, table, points) {
    table <- as.data.frame(table)
    if (nrow(table) != nrow(points) ||
        !identical(as.integer(table$label_year), as.integer(points$label_year)) ||
        !identical(as.integer(table$id), as.integer(points$id))) {
        stop("the vectors of ", method, " are not those of the points", call. = FALSE)
    }
    if (method == "ae_centre_y") {
        bands <- .sbsr_ae_bands
        valid <- table$ae_status %in% c("valid", "incomplete")
        values <- as.matrix(table[bands])
        values[!valid, ] <- 0
        cube <- "ALPHAEARTH"
    } else {
        bands <- .sbsr_tessera_bands
        valid <- table$status == "valid"
        values <- as.matrix(table[bands])
        values[!valid, ] <- 0
        values <- values / ifelse(valid, sqrt(rowSums(values^2)), 1)
        cube <- "TESSERA"
    }
    if (!all(is.finite(values))) {
        stop("the vectors of ", method, " are not finite", call. = FALSE)
    }
    rownames(values) <- NULL
    date <- as.Date(paste0(points$label_year, "-01-01"))
    flat <- tibble::tibble(
        row = seq_len(nrow(points)), longitude = points$longitude,
        latitude = points$latitude, start_date = date, end_date = date,
        label = points$class_reference, cube = cube, Index = date
    )
    flat <- dplyr::bind_cols(flat, tibble::as_tibble(values))
    # the row column keeps points with equal metadata apart
    samples <- tidyr::nest(flat, time_series = dplyr::all_of(c("Index", bands)))
    samples[["row"]] <- NULL
    class(samples) <- c("sits", "tbl_df", "tbl", "data.frame")
    samples
}

#' @title Write the predictions of a model
#' @name sbsr_write_predictions
#' @description One row per evaluation point, in their order, written under
#' a temporary name and renamed, so a stopped run leaves no partial file.
#' @param classified Result of `sits::sits_classify()` on the points.
#' @param points Evaluation points.
#' @param file Path of the parquet file, from `sbsr_prediction_file()`.
#' @return The path, invisibly.
sbsr_write_predictions <- function(classified, points, file) {
    predicted <- vapply(
        classified[["predicted"]], function(p) as.character(p[["class"]][[1L]]), character(1)
    )
    if (length(predicted) != nrow(points) || anyNA(predicted)) {
        stop("the prediction has not one class per point", call. = FALSE)
    }
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(file, ".tmp")
    arrow::write_parquet(
        data.frame(
            label_year = points$label_year, id = points$id,
            predicted = factor(predicted, levels = sort(unique(predicted), method = "radix"))
        ),
        tmp
    )
    file.rename(tmp, file)
    invisible(file)
}
