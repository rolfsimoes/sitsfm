#
# Draw the training sets of the SBSR 2027 experiments
# and the samples of each percent in each round
#
library(sits)
#
# 1. Parameters of the draws
#
seed <- 27072017
n_rounds <- 10
percents <- c(1, 5, 10, 15, 20, 25, 50, 75, 100)
results_dir <- "./data/results/sbsr2027"
dir.create(results_dir, recursive = TRUE, showWarnings = FALSE)
#
# 2. Draw the seeds of the rounds
#
set.seed(seed)
seeds <- sample.int(100000, n_rounds)
#
# 3. Read the labelled samples
#
samples <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "train/cerrado-labelled-samples.parquet",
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
#    that contains it, in every experiment and round
#
train_sets <- list(samples_exp1, samples_exp2)
draws <- tidyr::expand_grid(
    experiment = c(1, 2),
    round = seq_len(n_rounds)
) |>
    purrr::pmap(function(experiment, round) {
        draw <- sits_sample(
            data = train_sets[[experiment]],
            frac = 1,
            oversample = FALSE,
            seed = seeds[[round]]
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
            seed = seeds[[round]],
            id = draw$id,
            percent = draw$percent
        )
    }) |>
    purrr::list_rbind()
#
# 8. Save the pool of experiment 1 and the draws
#
utils::write.csv(
    data.frame(id = sort(pool_ids)),
    file.path(results_dir, "pool.csv"),
    row.names = FALSE
)
utils::write.csv(
    draws,
    file.path(results_dir, "draws.csv"),
    row.names = FALSE
)
