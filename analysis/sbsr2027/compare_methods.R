#
# Compare the methods of the SBSR 2027 experiments with bootstrap
# intervals of the macro F1 on the 2018 validation points
#
library(sits)
#
# 1. Parameters of the comparison
#
results_dir <- "./data/results/sbsr2027"
seed <- 2018
n_resamples <- 20000
# seed and n_resamples set the draws of steps 5 and 6; levels serve step 10
# 1 - a / k is the Bonferroni level of a sentence that joins k comparisons
conf_levels <- sort(unique(c(1 - 0.05 / (1:9), 1 - 0.10 / (1:9))))
#
# 2. Read the reference class and the stratum of the validation points
#
validation <- sits_from_hf(
    repo = "e-sensing/samples-cerrado-sbsr2027",
    file = "validation/cerrado-validation-2018.parquet",
    type = "dataset"
)
# the points keep the order of the file, which the draws below follow
points <- data.frame(
    id = validation$id,
    label = validation$label,
    stratum = validation$stratum
)
#
# 3. Read the predictions of every model
#
predictions <- list.files(
    path = results_dir,
    pattern = "^predictions_.*\\.csv$",
    full.names = TRUE
) |>
    purrr::map(utils::read.csv) |>
    purrr::list_rbind()
#
# 4. Arrange the predictions with one row per validation point
#    and one column per model
#
# a model is one experiment, method, percent and round;
# the models of a cell (experiment, method, percent) are sorted by round
models <- predictions |>
    dplyr::distinct(experiment, method, percent, round) |>
    dplyr::arrange(experiment, method, percent, round) |>
    dplyr::mutate(model = dplyr::row_number())
predictions <- dplyr::left_join(
    predictions,
    models,
    by = c("experiment", "method", "percent", "round")
)
predicted <- matrix(NA_character_, nrow = nrow(points), ncol = nrow(models))
predicted[cbind(match(predictions$id, points$id), predictions$model)] <-
    predictions$predicted
#
# 5. Resample the validation points within each stratum
#
# the points were sampled by stratum, so each resample keeps the size of
# every stratum; the weight of a point is the number of times it is picked
set.seed(seed)
strata <- sort(unique(points$stratum), method = "radix")
stratum_rows <- purrr::map(strata, function(s) which(points$stratum == s))
weights <- purrr::map(seq_len(n_resamples), function(i) {
    purrr::map(stratum_rows, function(rows) {
        rows[sample.int(length(rows), length(rows), replace = TRUE)]
    }) |>
        unlist() |>
        tabulate(nbins = nrow(points))
}) |>
    unlist() |>
    as.numeric() |>
    matrix(nrow = nrow(points))
#
# 6. Resample the training rounds of each experiment
#
# the rounds are drawn after all the points, one call per experiment;
# column i holds the rounds of resample i, as positions 1 to n_rounds
n_rounds <- length(unique(predictions$round))
round_draws <- purrr::map(c(1, 2), function(experiment) {
    sample.int(n_rounds, n_rounds * n_resamples, replace = TRUE) |>
        matrix(nrow = n_rounds)
})
#
# 7. Macro F1 with weights: a point counts as many times as its weight
#
macro_f1_weighted <- function(predicted, label, weights) {
    classes <- sort(unique(label), method = "radix")
    f1_sum <- purrr::reduce(classes, function(f1_sum, k) {
        # counts of all models (rows) in all resamples (columns) at once:
        # the indicator of predicting k times the weights of the points
        predicted_k <- (predicted == k) * 1
        is_k <- label == k
        n_predicted <- crossprod(predicted_k, weights)
        correct <- crossprod(
            predicted_k[is_k, , drop = FALSE],
            weights[is_k, , drop = FALSE]
        )
        n_reference <- colSums(weights[is_k, , drop = FALSE])
        f1_sum + 2 * correct / sweep(n_predicted, 2, n_reference, "+")
    }, .init = 0)
    f1_sum / length(classes)
}
#
# 8. Macro F1 of every model, with all weights 1 and in every resample
#
f1_estimate <- macro_f1_weighted(
    predicted = predicted,
    label = points$label,
    weights = matrix(1, nrow = nrow(points), ncol = 1)
)
f1_resamples <- macro_f1_weighted(
    predicted = predicted,
    label = points$label,
    weights = weights
)
#
# 9. Value of each cell: the mean macro F1 of its models
#    over the rounds drawn in each resample
#
cells <- models |>
    dplyr::group_by(experiment, method, percent) |>
    dplyr::summarise(rows = list(model), .groups = "drop")
# the first value of a cell is its estimate, over all rounds with all
# weights 1; the others are its values in the resamples
cell_values <- purrr::pmap(cells, function(experiment, method, percent, rows) {
    draws <- round_draws[[experiment]]
    f1_drawn <- f1_resamples[rows, , drop = FALSE][cbind(
        as.vector(draws),
        rep(seq_len(n_resamples), each = n_rounds)
    )]
    c(
        mean(f1_estimate[rows, 1]),
        colMeans(matrix(f1_drawn, nrow = n_rounds))
    )
}) |>
    stats::setNames(paste(cells$experiment, cells$method, cells$percent))
#
# 10. Interval of a comparison at every level, from the percentiles
#     of its values in the resamples
#
# a comparison is computed on the values of its cells, so its first
# value is its estimate and the others are its values in the resamples
interval_rows <- function(kind, contrast, percent, percent_base, values) {
    bounds <- stats::quantile(
        values[-1],
        probs = c((1 - conf_levels) / 2, (1 + conf_levels) / 2),
        names = FALSE
    )
    data.frame(
        kind = kind,
        contrast = contrast,
        percent = percent,
        percent_base = percent_base,
        level = conf_levels,
        estimate = values[1],
        lo = bounds[seq_along(conf_levels)],
        hi = bounds[-seq_along(conf_levels)]
    )
}
#
# 11. Comparisons within each experiment: each cell, the gain of a method
#     from one percent to another, two methods, and their gains
#
# a pair "A - B" has A before B in this order
method_order <- c(
    "tessera_unit_y", "ae_centre_y", "btwins", "vicreg", "lejepa",
    "ts_tempcnn6", "ts_mlp6"
)
within_experiments <- purrr::map(c(1, 2), function(e) {
    methods <- intersect(method_order, models$method[models$experiment == e])
    percents <- sort(unique(models$percent[models$experiment == e]))
    # no pair with one method and no step with one percent
    pairs <- tidyr::expand_grid(a = methods, b = methods) |>
        dplyr::filter(match(a, methods) < match(b, methods))
    steps <- tidyr::expand_grid(percent_base = percents, percent = percents) |>
        dplyr::filter(percent_base < percent)
    cell_rows <- tidyr::expand_grid(method = methods, percent = percents) |>
        purrr::pmap(function(method, percent) {
            interval_rows(
                kind = paste0("cell", e),
                contrast = method,
                percent = percent,
                percent_base = NA_real_,
                values = cell_values[[paste(e, method, percent)]]
            )
        })
    fraction_rows <- tidyr::expand_grid(method = methods, steps) |>
        purrr::pmap(function(method, percent_base, percent) {
            interval_rows(
                kind = paste0("fraction", e),
                contrast = method,
                percent = percent,
                percent_base = percent_base,
                values = cell_values[[paste(e, method, percent)]] -
                    cell_values[[paste(e, method, percent_base)]]
            )
        })
    experiment_rows <- tidyr::expand_grid(pairs, percent = percents) |>
        purrr::pmap(function(a, b, percent) {
            interval_rows(
                kind = paste0("experiment", e),
                contrast = paste(a, "-", b),
                percent = percent,
                percent_base = NA_real_,
                values = cell_values[[paste(e, a, percent)]] -
                    cell_values[[paste(e, b, percent)]]
            )
        })
    gain_rows <- tidyr::expand_grid(pairs, steps) |>
        purrr::pmap(function(a, b, percent_base, percent) {
            gain_a <- cell_values[[paste(e, a, percent)]] -
                cell_values[[paste(e, a, percent_base)]]
            gain_b <- cell_values[[paste(e, b, percent)]] -
                cell_values[[paste(e, b, percent_base)]]
            interval_rows(
                kind = paste0("gain_difference", e),
                contrast = paste(a, "-", b),
                percent = percent,
                percent_base = percent_base,
                values = gain_a - gain_b
            )
        })
    purrr::list_rbind(c(cell_rows, fraction_rows, experiment_rows, gain_rows))
}) |>
    purrr::list_rbind()
#
# 12. Comparisons between the experiments: the drop of a method from
#     experiment 1 to experiment 2, and the drops of two methods
#
# the rounds of the two experiments were drawn apart, so a drop has
# no pairing by round
methods <- method_order |>
    intersect(models$method[models$experiment == 1]) |>
    intersect(models$method[models$experiment == 2])
percents <- sort(intersect(
    models$percent[models$experiment == 1],
    models$percent[models$experiment == 2]
))
pairs <- tidyr::expand_grid(a = methods, b = methods) |>
    dplyr::filter(match(a, methods) < match(b, methods))
drop_rows <- tidyr::expand_grid(method = methods, percent = percents) |>
    purrr::pmap(function(method, percent) {
        interval_rows(
            kind = "drop",
            contrast = method,
            percent = percent,
            percent_base = NA_real_,
            values = cell_values[[paste(1, method, percent)]] -
                cell_values[[paste(2, method, percent)]]
        )
    })
drop_difference_rows <- tidyr::expand_grid(pairs, percent = percents) |>
    purrr::pmap(function(a, b, percent) {
        drop_a <- cell_values[[paste(1, a, percent)]] -
            cell_values[[paste(2, a, percent)]]
        drop_b <- cell_values[[paste(1, b, percent)]] -
            cell_values[[paste(2, b, percent)]]
        interval_rows(
            kind = "drop_difference",
            contrast = paste(a, "-", b),
            percent = percent,
            percent_base = NA_real_,
            values = drop_a - drop_b
        )
    })
between_experiments <- purrr::list_rbind(c(drop_rows, drop_difference_rows))
#
# 13. Save the intervals of every comparison at every level
#
utils::write.csv(
    dplyr::bind_rows(within_experiments, between_experiments),
    file.path(results_dir, "bootstrap_intervals.csv"),
    row.names = FALSE
)
