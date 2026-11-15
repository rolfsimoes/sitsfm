# A small set of samples built by arithmetic, with no random numbers: classes in
# mixed case, one with 5 samples, rows in no class order, four label years.
stand_in_samples <- function() {
    label <- rep(
        c("Cerrado", "Pasture", "Water", "mangrove", "Z_small", "a_small"),
        times = c(120, 150, 100, 40, 5, 5)
    )
    n <- length(label)
    year <- rep(c(2018L, 2020L, 2022L, 2024L), length.out = n)
    shuffle <- order((seq_len(n) * 137L) %% 421L)
    data.frame(
        label = label[shuffle],
        end_date = paste0(year[shuffle], "-12-31"),
        stringsAsFactors = FALSE
    )
}

# The stand-in as a sits tibble, with a series of one date, since
# sits_sample() needs one
stand_in_sits <- function() {
    s <- stand_in_samples()
    samples <- tibble::tibble(
        longitude = 0, latitude = 0,
        start_date = as.Date(s$end_date) - 364L,
        end_date = as.Date(s$end_date),
        label = s$label, cube = "stand-in",
        time_series = list(tibble::tibble(
            Index = as.Date("2018-01-01"), NDVI = 0
        ))
    )
    class(samples) <- c("sits", class(samples))
    samples
}

# A stand-in evaluation: 2 experiments, 2 fractions, 3 methods, 10 rounds and
# 200 points. Methods same and twin predict alike; only worse loses from
# experiment 1 to 2 (10% and then 40% of the points wrong).
stand_in_evaluation <- function() {
    n_points <- 200L
    truth <- rep(c("Pasture", "Silviculture"), each = n_points / 2L)
    flip <- function(share) {
        out <- truth
        hit <- seq_len(round(share * n_points / 2L))
        hit <- c(hit, n_points / 2L + hit)
        out[hit] <- ifelse(truth[hit] == "Pasture", "Silviculture", "Pasture")
        out
    }
    evaluation <- expand.grid(
        experiment = 1:2, round = 1:10, percent = c(1L, 100L),
        method = c("same", "twin", "worse"), stringsAsFactors = FALSE
    )
    pred <- vapply(seq_len(nrow(evaluation)), function(i) {
        worse <- evaluation$method[i] == "worse" && evaluation$experiment[i] == 2L
        flip(if (worse) 0.4 else 0.1)
    }, character(n_points))
    evaluation$macro_f1 <- sbsr_macro_f1(pred, truth)[, 1]
    list(
        evaluation = evaluation, pred = pred, reference = truth,
        stratum = rep("s1", n_points)
    )
}

# The prediction files of the stand-in, in the layout of the evaluation
write_stand_in_predictions <- function(s, dir, ids) {
    for (i in seq_len(nrow(s$evaluation))) {
        file <- sbsr_prediction_file(dir, s$evaluation[i, ])
        dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
        arrow::write_parquet(
            data.frame(id = ids, predicted = factor(s$pred[, i])), file
        )
    }
}
