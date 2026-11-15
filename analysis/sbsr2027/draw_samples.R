# Draw the training samples of the two experiments of the SBSR 2027 paper
#
library(sits)
library(sitsfm)
#
# Folder of the draws, training fractions in percent and number of rounds
#
draws_dir <- "./data/results/sbsr2027/draws"
percents <- c(1L, 5L, 10L, 15L, 20L, 25L, 50L, 75L, 100L)
n_rounds <- 10
#
# 1. Read the labelled samples from Hugging Face; id is the row number
#
samples <- sits_from_hf(
    repo = "e-sensing/samples_cerrado",
    file = "labelled_samples_cerrado.parquet",
    type = "dataset"
)
samples$id <- seq_len(nrow(samples))
year <- as.integer(format(samples$end_date, "%Y"))
#
# 2. Get the pools of the experiments: experiment 2 leaves 2018 out, and
#    experiment 1 draws the same class sizes among all years
#
pool_2 <- samples[year != 2018, ]
sizes <- table(pool_2$label)
shuffled <- sits_sample(samples, frac = 1, oversample = FALSE, seed = 1524L)
drawn <- shuffled |>
    dplyr::group_by(label) |>
    dplyr::filter(dplyr::row_number() <= sizes[[label[[1]]]])
pool_1 <- samples[samples$id %in% drawn$id, ]
pools <- list(pool_1, pool_2)
sbsr_write_csv(
    x = data.frame(id = pool_1$id),
    file = file.path(draws_dir, "experiment-1", "pool.csv")
)
#
# 3. Get one seed per round
#
seeds <- sbsr_round_seeds(seed = 1524L, n_rounds = n_rounds)
#
# 4. Draw the nested fractions of each round of each experiment: with the
#    same seed, the samples of a fraction are among those of a larger one
#
for (experiment in 1:2) {
    pool <- pools[[experiment]]
    for (round in seq_len(n_rounds)) {
        # percent is the smallest fraction that holds each sample
        percent <- integer(nrow(pool))
        for (p in rev(percents)) {
            train <- sits_sample(
                pool,
                frac = p / 100,
                oversample = FALSE,
                min_samples_class = 6L,
                seed = seeds[[round]]
            )
            percent[pool$id %in% train$id] <- p
        }
        sbsr_write_csv(
            x = data.frame(id = pool$id, percent = percent),
            file = file.path(
                draws_dir,
                paste0("experiment-", experiment),
                sprintf("round_%02d.csv", round)
            )
        )
    }
}
