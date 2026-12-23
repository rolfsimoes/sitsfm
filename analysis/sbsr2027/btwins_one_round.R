#
# Draw the training sets of round 1, train MLP on the embeddings
# of the Barlow Twins encoder and measure accuracy and macro F1
# on the 2018 validation points, one cell at a time
#
library(sits)
#
# 1. Parameters of the run
#
seed <- 27072017
n_rounds <- 10
round <- 1
percents <- c(1, 5, 10, 15, 20, 25, 50, 75, 100)
experiments <- c(1, 2)
#
# 2. Draw the seeds of the rounds and keep the seed of round 1
#
set.seed(seed)
seeds <- sample.int(100000, n_rounds)
round_seed <- seeds[[round]]
#
# 3. Read the labelled samples
#
samples <- sits_from_hf(
    repo = "e-sensing/samples_cerrado",
    file = "labelled_samples_cerrado.parquet",
    type = "dataset"
)
# the id of a sample is its row in the file
samples$id <- seq_len(nrow(samples))
#
# 4. Experiment 2: the samples of 2020, 2022 and 2024
#
samples_exp2 <- dplyr::filter(samples, format(end_date, "%Y") != "2018")
#
# 5. Experiment 1: a pool of all years with the class counts of experiment 2
#
class_counts <- dplyr::count(samples_exp2, label, name = "n_exp2")
pool_ids <- sits_sample(
    data = samples,
    frac = 1,
    oversample = FALSE,
    seed = seed
) |>
    dplyr::group_by(label) |>
    dplyr::mutate(rank = dplyr::row_number()) |>
    dplyr::ungroup() |>
    dplyr::inner_join(class_counts, by = "label") |>
    dplyr::filter(rank <= n_exp2) |>
    dplyr::pull(id)
samples_exp1 <- dplyr::filter(samples, id %in% pool_ids)
#
# 6. Size of a class of n samples at p percent, at least 6 samples
#
class_size <- function(n, p) {
    # in R, %/% binds tighter than *
    pmax((n * p) %/% 100, pmin(6, n))
}
#
# 7. Assign each sample of a training set to the smallest percent
#    that contains it, in each experiment of round 1
#
train_sets <- list(samples_exp1, samples_exp2)
draws <- purrr::map(experiments, function(experiment) {
    draw <- sits_sample(
        data = train_sets[[experiment]],
        frac = 1,
        oversample = FALSE,
        seed = round_seed
    ) |>
        dplyr::group_by(label) |>
        dplyr::mutate(
            rank = dplyr::row_number(),
            n_class = dplyr::n()
        ) |>
        dplyr::ungroup() |>
        dplyr::mutate(
            percent = purrr::map2_dbl(rank, n_class, function(r, n) {
                min(percents[r <= class_size(n, percents)])
            })
        ) |>
        dplyr::arrange(id)
    data.frame(
        experiment = experiment,
        round = round,
        seed = round_seed,
        id = draw$id,
        percent = draw$percent
    )
}) |>
    purrr::list_rbind()
#
# 8. Read the Barlow Twins encoder on main of Hugging Face, the one
#    uploaded on 23 Dec 2026 (pretrained on MPS with sits 2.0)
#
encoder <- sits_from_hf(
    repo = "e-sensing/encoders_cerrado",
    file = "ssl_btwins_tcnn_model_2017_2024.rds",
    type = "model"
)
# to classify with a local encoder, such as the one of pretrain_btwins.R:
# encoder <- readRDS("ssl_btwins_tcnn_model_2017_2024_batch128.rds")
#
# 9. Read the validation points
#
validation <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "validation/cerrado-validation-2018.parquet",
    type = "dataset"
)
#
# 10. Encode the samples and the validation points
#
inputs <- sits_encode(
    data = samples,
    encoder = encoder
)
validation_inputs <- sits_encode(
    data = validation,
    encoder = encoder
)
#
# 11. Macro F1: the mean F1 over the classes of the reference
#
macro_f1_score <- function(reference, predicted) {
    purrr::map_dbl(unique(reference), function(k) {
        correct <- sum(reference == k & predicted == k)
        n_predicted <- sum(predicted == k)
        n_reference <- sum(reference == k)
        2 * correct / (n_predicted + n_reference)
    }) |>
        mean()
}
#
# 12. The reference class of each validation point
#
reference <- data.frame(
    id = validation$id,
    label = validation$label
)
#
# 13. Accuracy and macro F1 of Barlow Twins in the delivered paper,
#     mean over 10 rounds on 3,087 points; used only for the print
#
paper_btwins <- data.frame(
    experiment = rep(experiments, each = length(percents)),
    percent = rep(percents, times = length(experiments)),
    accuracy = c(
        0.7629, 0.7746, 0.7807, 0.7813, 0.7824,
        0.7862, 0.7895, 0.7901, 0.7905,
        0.7613, 0.7721, 0.7799, 0.7820, 0.7821,
        0.7866, 0.7864, 0.7895, 0.7912
    ),
    macro_f1 = c(
        0.7472, 0.7653, 0.7691, 0.7701, 0.7702,
        0.7772, 0.7804, 0.7849, 0.7827,
        0.7466, 0.7594, 0.7687, 0.7715, 0.7724,
        0.7791, 0.7782, 0.7836, 0.7860
    )
)
#
# 14. Train an MLP on each draw, classify the validation points
#     and print the accuracy of each cell as soon as it is done
#
method <- "btwins"
cells <- tidyr::expand_grid(
    experiment = experiments,
    percent = percents
) |>
    dplyr::mutate(cell = dplyr::row_number())
# a line for the job monitor, not for a person
cat("tether-progress: 0/", nrow(cells), "\n", sep = "")
flush(stdout())
accuracy <- cells |>
    purrr::pmap(function(experiment, percent, cell) {
        draw <- draws[draws$experiment == experiment, ]
        train_ids <- draw$id[draw$percent <= percent]
        train_samples <- dplyr::filter(
            inputs,
            id %in% train_ids
        )
        model <- sits_train(
            samples = train_samples,
            ml_method = sits_mlp(
                seed = round_seed
            )
        )
        classified <- sits_classify(
            data = validation_inputs,
            ml_model = model
        )
        prediction <- data.frame(
            id = classified$id,
            predicted = purrr::map_chr(classified$predicted, function(pred) {
                pred$class[[1]]
            })
        ) |>
            dplyr::left_join(reference, by = "id")
        result <- data.frame(
            experiment = experiment,
            round = round,
            seed = round_seed,
            percent = percent,
            method = method,
            n_train = nrow(train_samples),
            accuracy = mean(prediction$predicted == prediction$label),
            macro_f1 = macro_f1_score(prediction$label, prediction$predicted)
        )
        paper <- paper_btwins[paper_btwins$experiment == experiment &
            paper_btwins$percent == percent, ]
        cat(sprintf(
            paste0(
                "experiment %d %3d%%: accuracy %.4f  macro F1 %.4f",
                "  (paper macro F1 %.4f)\n"
            ),
            experiment, percent, result$accuracy, result$macro_f1,
            paper$macro_f1
        ))
        cat("tether-progress: ", cell, "/", nrow(cells), "\n", sep = "")
        flush(stdout())
        result
    }) |>
    purrr::list_rbind()
#
# 15. Save the accuracy of every cell
#
results_dir <- "./data/results/sbsr2027"
dir.create(results_dir, recursive = TRUE, showWarnings = FALSE)
utils::write.csv(
    accuracy,
    file.path(results_dir, "btwins_one_round.csv"),
    row.names = FALSE
)
cat("btwins_one_round:", nrow(accuracy), "cells done\n")
