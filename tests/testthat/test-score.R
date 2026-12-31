# The functions and the run of score_models.R, which scores every model on
# the evaluation points of 2018 from its predictions and writes the bootstrap
# intervals of the comparisons of the paper
methods <- c(
    "btwins", "vicreg", "lejepa", "ts_mlp6", "ts_tempcnn6", "ae_centre_y", "tessera_unit_y"
)
# a saved model with its metadata, as train_models.R leaves them with the
# seeds of the paper and the fields in `meta`, and its predictions
write_stand_in_prediction <- function(predictions_dir, models_dir, task, ids, pred,
                                      meta = list()) {
    name <- sprintf(
        "experiment-%d/round-%02d/experiment_%d_round_%02d_%s_p%03d",
        task$experiment, task$round, task$experiment, task$round, task$method, task$percent
    )
    rds <- file.path(models_dir, paste0(name, ".rds"))
    dir.create(dirname(rds), recursive = TRUE, showWarnings = FALSE)
    saveRDS(list(pred = pred), rds)
    jsonlite::write_json(
        c(as.list(task), seed = 27072017L, round_seed = paper_round_seeds[[task$round]],
            model_md5 = unname(tools::md5sum(rds)), meta),
        sub("[.]rds$", ".json", rds), auto_unbox = TRUE, digits = NA
    )
    file <- file.path(predictions_dir, paste0(name, "_pred.parquet"))
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    arrow::write_parquet(data.frame(
        experiment = task$experiment, round = task$round, percent = task$percent,
        method = task$method, model = rds, model_md5 = unname(tools::md5sum(rds)),
        id = ids, predicted = pred
    ), file)
    rds
}
encoders_dir <- file.path("data", "results", "sbsr2027", "encoders")
# the three encoders in the folder, pinned in the copy of dataset.R; gives
# their md5 by method
write_score_encoders <- function() {
    dir.create(encoders_dir, recursive = TRUE, showWarnings = FALSE)
    md5 <- character()
    for (method in c("btwins", "vicreg", "lejepa")) {
        file <- file.path(encoders_dir, sprintf("ssl_%s_tcnn_model_2017_2024.rds", method))
        saveRDS(paste("encoder", method), file)
        pin_encoders(file)
        md5[[method]] <- unname(tools::md5sum(file))
    }
    md5
}
# 2 experiments, 2 fractions, 3 methods, 10 rounds and 200 points; same and
# twin predict alike, and only worse loses from experiment 1 to 2
stand_in_evaluation <- function(macro_f1) {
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
    evaluation$macro_f1 <- macro_f1(pred, truth)[, 1]
    list(evaluation = evaluation, pred = pred, reference = truth, stratum = rep("s1", n_points))
}

test_that("macro F1 is the mean of the class F1, by hand", {
    fns <- script_functions("score_models.R")
    # Reference A A A B. Model 1 predicts A A B B: A has TP 2, predicted 2,
    # true 3, F1 4/5; B has TP 1, predicted 2, true 1, F1 2/3.
    # Model 2 predicts C A A A: A has F1 2/3 and B has F1 0.
    pred <- cbind(c("A", "A", "B", "B"), c("C", "A", "A", "A"))
    reference <- c("A", "A", "A", "B")
    got <- fns$macro_f1(pred, reference)
    expect_equal(got[1, 1], (4 / 5 + 2 / 3) / 2)
    expect_equal(got[2, 1], (2 / 3 + 0) / 2)
    # weights 2 1 0 1 count point 1 twice and leave point 3 out: for model 1
    # both classes have F1 1
    got <- fns$macro_f1(pred, reference, weights = cbind(c(2, 1, 0, 1)))
    expect_equal(got[1, 1], 1)
})

test_that("the summary of a model has the numbers worked out by hand", {
    fns <- script_functions("score_models.R")
    # reference A A A A B B B C C C, predicted A A B Water B B A C A C:
    # 6 right; A 2 right of 4 predicted and 4 true, F1 0.5; B 2 of 3 and 3,
    # F1 2/3; C 2 of 2 and 3, F1 0.8; Water has no F1 of its own
    reference <- rep(c("A", "B", "C"), c(4, 3, 3))
    pred <- cbind(c("A", "A", "B", "Water", "B", "B", "A", "C", "A", "C"), reference)
    models <- data.frame(experiment = 1:2, round = 1L, percent = 5L, method = c("a", "b"))
    expect_equal(fns$weighted_f1(pred, reference), c(0.64, 1))
    got <- fns$score(models, pred, reference)
    expect_identical(names(got), c(
        "experiment", "round", "percent", "method", "n_points", "n_correct",
        "accuracy", "macro_f1", "weighted_f1"
    ))
    expect_identical(got$n_points, c(10L, 10L))
    expect_identical(got$n_correct, c(6L, 10L))
    expect_equal(got$accuracy, c(0.6, 1))
    expect_equal(got$macro_f1, c((0.5 + 2 / 3 + 0.8) / 3, 1))
    # (4 * 0.5 + 3 * 2 / 3 + 3 * 0.8) / 10
    expect_equal(got$weighted_f1, c(0.64, 1))
})

test_that("a resample keeps the size of each stratum and its spread", {
    fns <- script_functions("score_models.R")
    set.seed(1)
    stratum <- rep(c("s1", "s2", "s3"), c(400L, 100L, 30L))
    w <- fns$stratum_resamples(stratum, 3000L)
    for (s in unique(stratum)) {
        expect_true(all(colSums(w[stratum == s, , drop = FALSE]) == sum(stratum == s)))
    }
    # sd of a share against the closed formula of stratified sampling
    right <- as.double(rep(c(1, 0, 1, 0, 1, 0), c(360L, 40L, 50L, 50L, 15L, 15L)))
    n <- length(right)
    p_h <- tapply(right, stratum, mean)
    n_h <- tapply(right, stratum, length)
    formula_sd <- sqrt(sum((n_h / n)^2 * p_h * (1 - p_h) / n_h))
    boot_sd <- stats::sd(colSums(w * right) / n)
    expect_lt(abs(boot_sd / formula_sd - 1), 0.1)
})

test_that("contrasts find a loss and call alike models equal", {
    fns <- script_functions("score_models.R")
    s <- stand_in_evaluation(fns$macro_f1)
    contrasts <- function(seed, methods = c("same", "twin", "worse")) {
        set.seed(seed)
        fns$bootstrap_contrasts(
            s$evaluation, s$pred, s$reference, s$stratum,
            n_resamples = 200L, embeddings = c("same", "twin", "worse"), methods = methods
        )
    }
    res <- contrasts(2L)
    row <- function(kind, label, pct) {
        res[res$kind == kind & res$contrast == label & res$percent == pct, ]
    }
    # every model shares each resample: alike predictions differ by zero
    x <- row("experiment2", "same - twin", 100L)
    expect_identical(c(x$points_lo, x$points_hi, x$both_lo, x$both_hi), rep(0, 4))
    expect_false(x$both_clear)
    y <- row("drop", "worse", 1L)
    expect_true(y$both_clear)
    f1 <- s$evaluation$macro_f1
    worse <- s$evaluation$percent == 1 & s$evaluation$method == "worse"
    expect_equal(
        y$estimate,
        f1[worse & s$evaluation$experiment == 1][1] - f1[worse & s$evaluation$experiment == 2][1]
    )
    expect_false(row("drop", "same", 1L)$both_clear)
    # worse predicts as same in experiment 1: a pair read from experiment 2
    # would differ there
    z <- row("experiment1", "same - worse", 1L)
    expect_identical(c(z$estimate, z$both_lo, z$both_hi), rep(0, 3))
    expect_false(z$both_clear)
    expect_true(row("experiment2", "same - worse", 1L)$both_clear)
    # same keeps its score in both experiments, so its drop minus the drop of
    # worse is minus the drop of worse, in every resample
    d <- row("drop_difference", "same - worse", 1L)
    expect_equal(d$estimate, -y$estimate)
    expect_equal(c(d$both_lo, d$both_hi), -c(y$both_hi, y$both_lo))
    expect_true(d$both_clear)
    x <- row("drop_difference", "same - twin", 100L)
    expect_identical(c(x$estimate, x$both_lo, x$both_hi), rep(0, 3))
    # 3 drops, then 3 pairs in experiment 2, 3 in experiment 1 and 3
    # differences of drops, at 2 fractions
    expect_identical(
        unique(res$kind), c("drop", "experiment2", "experiment1", "drop_difference")
    )
    expect_equal(nrow(res), 4L * 3L * 2L)
    # the new comparisons leave the draws and rows of the earlier ones as they were
    old <- res$kind %in% c("drop", "experiment2")
    expect_identical(res[old, ], contrasts(2L, methods = character())[seq_len(sum(old)), ])
    # the same seed gives the same table
    expect_identical(contrasts(2L), res)
})

test_that("an interval at a level is the quantile of its resamples, by hand", {
    fns <- script_functions("score_models.R")
    # 101 resamples 1 to 101: the quantile of type 7 at p is 1 + 100 p, so
    # 95% gives 3.5 and 98.5, and 90% gives 6 and 96
    value <- list(exact = 0.5, points = as.double(1:101), both = as.double(1:101))
    got <- fns$interval_rows("cell1", "a", 5L, NA_integer_, value, c(0.95, 0.90))
    expect_identical(names(got), c(
        "kind", "contrast", "percent", "percent_base", "level", "estimate", "lo", "hi"
    ))
    expect_identical(got$level, c(0.95, 0.90))
    expect_equal(got$estimate, c(0.5, 0.5))
    expect_equal(got$lo, c(3.5, 6))
    expect_equal(got$hi, c(98.5, 96))
})

test_that("every comparison of the five kinds comes from the same resamples", {
    fns <- script_functions("score_models.R")
    s <- stand_in_evaluation(fns$macro_f1)
    # worse predicts every point right in experiment 1 at 100%: its cell is 1
    # in every resample, so its gain from 1% mirrors its cell at 1%
    perfect <- s$evaluation$method == "worse" & s$evaluation$experiment == 1L &
        s$evaluation$percent == 100L
    s$pred[, perfect] <- s$reference
    methods <- c("same", "twin", "worse")
    levels <- c(0.95, 0.90)
    set.seed(2L)
    cell <- fns$bootstrap_cells(s$evaluation, s$pred, s$reference, s$stratum, 200L)
    res <- fns$interval_table(cell, s$evaluation, methods, levels)
    row <- function(kind, label, pct, level = 0.95) {
        res[res$kind == kind & res$contrast == label & res$percent == pct &
            res$level == level, ]
    }
    # per experiment 6 cells, 3 gains, 6 pairs and 3 differences of gains; then
    # 6 drops and 6 differences of drops; each at 2 levels
    expect_identical(unique(res$kind), c(
        "cell1", "fraction1", "experiment1", "gain_difference1",
        "cell2", "fraction2", "experiment2", "gain_difference2",
        "drop", "drop_difference"
    ))
    expect_equal(nrow(res), (2L * (6L + 3L + 6L + 3L) + 6L + 6L) * 2L)
    expect_identical(unique(res$percent_base[res$kind == "fraction1"]), 1L)
    expect_true(all(is.na(res$percent_base[res$kind == "drop"])))
    # a cell is the mean macro F1 of its rounds
    f1 <- fns$macro_f1(s$pred, s$reference)[, 1L]
    worse_1 <- s$evaluation$method == "worse" & s$evaluation$experiment == 1L &
        s$evaluation$percent == 1L
    expect_equal(row("cell1", "worse", 1L)$estimate, mean(f1[worse_1]))
    expect_identical(c(row("cell1", "worse", 100L)$lo, row("cell1", "worse", 100L)$hi), c(1, 1))
    for (level in levels) {
        g <- row("fraction1", "worse", 100L, level)
        k <- row("cell1", "worse", 1L, level)
        expect_equal(c(g$estimate, g$lo, g$hi), 1 - c(k$estimate, k$hi, k$lo))
    }
    # same and twin predict alike: every comparison of the two is zero
    x <- res[res$contrast == "same - twin", ]
    expect_true(all(x$estimate == 0 & x$lo == 0 & x$hi == 0))
    # same scores alike at both fractions: it gains zero in every resample
    y <- res[res$kind == "fraction2" & res$contrast == "same", ]
    expect_true(all(y$estimate == 0 & y$lo == 0 & y$hi == 0))
    # a 90% interval lies inside the 95% interval of the same comparison
    keys <- c("kind", "contrast", "percent", "percent_base")
    both <- merge(
        res[res$level == 0.95, c(keys, "lo", "hi")], res[res$level == 0.90, c(keys, "lo", "hi")],
        by = keys, suffixes = c("_95", "_90")
    )
    expect_true(all(both$lo_90 >= both$lo_95 & both$hi_90 <= both$hi_95))
    # the 95% bounds of the comparisons the paper already had are those of
    # contrast_table on the same draws
    set.seed(2L)
    old <- fns$bootstrap_contrasts(
        s$evaluation, s$pred, s$reference, s$stratum,
        n_resamples = 200L, embeddings = methods, methods = methods
    )
    new <- res[res$level == 0.95 & res$kind %in% unique(old$kind), ]
    m <- merge(old, new, by = c("kind", "contrast", "percent"))
    expect_equal(nrow(m), nrow(old))
    expect_equal(m$estimate.x, m$estimate.y)
    expect_equal(m$both_lo, m$lo)
    expect_equal(m$both_hi, m$hi)
    # the same seed gives the same table
    set.seed(2L)
    again <- fns$bootstrap_cells(s$evaluation, s$pred, s$reference, s$stratum, 200L)
    expect_identical(fns$interval_table(again, s$evaluation, methods, levels), res)
})

test_that("the strata are drawn in the radix order of their names", {
    fns <- script_functions("score_models.R")
    # names whose order differs between a locale and radix: "B" before "a"
    stratum <- rep(c("a", "B"), c(3L, 2L))
    set.seed(5L)
    got <- fns$stratum_resamples(stratum, 1L)[, 1L]
    set.seed(5L)
    b <- sample.int(2L, 2L, replace = TRUE)
    a <- sample.int(3L, 3L, replace = TRUE)
    expect_identical(got, as.double(c(tabulate(a, 3L), tabulate(b, 2L))))
})

test_that("the predictions are read in the order of the points, from current models", {
    fns <- script_functions("score_models.R")
    dir <- withr::local_tempdir()
    predictions_dir <- file.path(dir, "predictions")
    models_dir <- file.path(dir, "models")
    ids <- c(11L, 12L, 13L)
    tasks <- data.frame(
        experiment = c(2L, 1L, 1L), round = 1L, percent = c(1L, 5L, 1L),
        method = c("btwins", "btwins", "ts_mlp6")
    )
    preds <- list(c("A", "B", "B"), c("A", "A", "B"), c("B", "B", "B"))
    rds <- vapply(1:3, function(i) {
        write_stand_in_prediction(predictions_dir, models_dir, tasks[i, ], ids, preds[[i]])
    }, "")
    got <- fns$read_predictions(predictions_dir, models_dir, ids)
    # in the order of experiment, round, fraction and method
    expect_identical(got$models$experiment, c(1L, 1L, 2L))
    expect_identical(got$models$percent, c(1L, 5L, 1L))
    expect_identical(got$models$method, c("ts_mlp6", "btwins", "btwins"))
    expect_identical(unname(got$pred), cbind(preds[[3]], preds[[2]], preds[[1]]))
    expect_error(fns$read_predictions(predictions_dir, models_dir, rev(ids)), "order")
    # a model trained again after its prediction
    saveRDS(list(pred = "other"), rds[[2]])
    expect_error(fns$read_predictions(predictions_dir, models_dir, ids), "current")
    write_stand_in_prediction(predictions_dir, models_dir, tasks[2, ], ids, preds[[2]])
    # a model with no prediction
    saveRDS(list(), file.path(models_dir, "experiment-2", "round-01", "extra.rds"))
    expect_error(fns$read_predictions(predictions_dir, models_dir, ids), "prediction")
})

test_that("score_models.R writes the summary and the contrasts of the predictions", {
    script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "score_models.R"))
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    results_dir <- "./data/results/sbsr2027"
    # 20 points; every model is right at every point except ts_mlp6 in
    # experiment 2, which calls the first 2 Pasture points Cerrado
    series <- tibble::tibble(
        id = 1:20, label = rep(c("Pasture", "Cerrado"), each = 10L),
        stratum = rep(c("tc11", "tc1_v14a3"), each = 10L)
    )
    tasks <- expand.grid(
        method = methods, experiment = 1:2, round = 1:2, percent = 1L,
        stringsAsFactors = FALSE
    )
    encoder_md5 <- write_score_encoders()
    for (i in seq_len(nrow(tasks))) {
        pred <- series$label
        if (tasks$method[[i]] == "ts_mlp6" && tasks$experiment[[i]] == 2L) {
            pred[1:2] <- "Cerrado"
        }
        meta <- if (tasks$method[[i]] %in% names(encoder_md5)) {
            list(encoder_md5 = encoder_md5[[tasks$method[[i]]]])
        } else {
            list()
        }
        write_stand_in_prediction(
            file.path(results_dir, "predictions"), file.path(results_dir, "models"),
            tasks[i, ], series$id, pred, meta
        )
    }
    env <- new.env()
    env$sits_from_hf <- function(repo, file, type) {
        if (repo != dataset_names$dataset_repo ||
            file != "evaluation/cerrado-evaluation-2018.parquet") {
            stop("unknown file ", repo, " ", file)
        }
        series
    }
    # the script expects the 3,780 models of the paper; the stand-in has 28
    lines <- readLines(script)
    at <- grep("^n_expected <- ", lines)
    stopifnot(length(at) == 1L)
    paper <- lines
    lines[[at]] <- "n_expected <- 28L"
    expect_error(eval(parse(text = paper), envir = new.env(parent = env)), "28 models.*3780")
    unlink("data/results/sbsr2027/accuracy_evaluation_2018.csv")
    eval(parse(text = lines), envir = env)
    summary_file <- file.path(results_dir, "accuracy_evaluation_2018.csv")
    contrasts_file <- file.path(results_dir, "bootstrap_contrasts.csv")
    intervals_file <- file.path(results_dir, "bootstrap_intervals.csv")
    got <- utils::read.csv(summary_file)
    expect_identical(nrow(got), 28L)
    worse <- got$method == "ts_mlp6" & got$experiment == 2L
    # Pasture 8 right of 8 predicted and 10 true, F1 8/9; Cerrado 10 of 12
    # and 10, F1 10/11
    f1 <- (8 / 9 + 10 / 11) / 2
    expect_identical(got$n_correct[worse], c(18L, 18L))
    expect_equal(got$accuracy[worse], c(0.9, 0.9))
    expect_equal(got$macro_f1[worse], c(f1, f1))
    expect_equal(got$weighted_f1[worse], c(f1, f1))
    expect_true(all(got$macro_f1[!worse] == 1))
    contrasts <- utils::read.csv(contrasts_file)
    # at the one fraction: 7 drops, 10 pairs of embeddings in experiment 2,
    # 21 pairs of methods in experiment 1 and 21 of their drops
    expect_identical(nrow(contrasts), 7L + 10L + 21L + 21L)
    drop <- contrasts[contrasts$kind == "drop", ]
    expect_equal(drop$estimate[drop$contrast == "ts_mlp6"], 1 - f1)
    expect_identical(drop$estimate[drop$contrast == "btwins"], 0)
    pair <- function(kind, label) {
        contrasts$estimate[contrasts$kind == kind & contrasts$contrast == label]
    }
    # every model is right at every point of experiment 1
    expect_identical(pair("experiment1", "btwins - ts_mlp6"), 0)
    expect_equal(pair("drop_difference", "ts_tempcnn6 - ts_mlp6"), f1 - 1)
    expect_equal(pair("drop_difference", "tessera_unit_y - ts_mlp6"), f1 - 1)
    expect_identical(pair("drop_difference", "tessera_unit_y - btwins"), 0)
    # the paper reports intervals of 20,000 resamples
    expect_identical(sum(paper == "n_resamples <- 20000"), 1L)
    intervals <- utils::read.csv(intervals_file)
    # 14 levels: 95% and 90%, and 1 - 0.05 / k and 1 - 0.10 / k for k up to 9
    # without the 4 that repeat (k = 2, 4, 6, 8 at 0.10)
    levels <- sort(unique(intervals$level))
    expect_identical(length(levels), 14L)
    expect_equal(range(levels), c(0.90, 1 - 0.05 / 9))
    # at the one fraction, per experiment 7 cells and 21 pairs, then 7 drops
    # and 21 differences of drops; no gain between fractions
    expect_identical(nrow(intervals), (2L * (7L + 21L) + 7L + 21L) * 14L)
    expect_false(any(grepl("fraction|gain", intervals$kind)))
    at95 <- intervals[intervals$level == 0.95, ]
    m <- merge(contrasts, at95, by = c("kind", "contrast", "percent"))
    expect_identical(nrow(m), nrow(contrasts))
    expect_equal(m$both_lo, m$lo)
    expect_equal(m$both_hi, m$hi)
    cell <- at95[at95$kind == "cell2" & at95$contrast == "ts_mlp6", ]
    expect_equal(cell$estimate, f1)
    # a second run gives the same files
    files <- c(summary_file, contrasts_file, intervals_file)
    before <- unname(tools::md5sum(files))
    eval(parse(text = lines), envir = env)
    expect_identical(unname(tools::md5sum(files)), before)
})

test_that("score_models.R stops on a model of another round seed, or with none", {
    script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "score_models.R"))
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    results_dir <- "./data/results/sbsr2027"
    series <- tibble::tibble(
        id = 1:4, label = c("Pasture", "Pasture", "Cerrado", "Cerrado"), stratum = "tc11"
    )
    tasks <- data.frame(experiment = 1L, round = c(1L, 2L), percent = 1L, method = "ts_mlp6")
    rds <- vapply(1:2, function(i) {
        write_stand_in_prediction(
            file.path(results_dir, "predictions"), file.path(results_dir, "models"),
            tasks[i, ], series$id, series$label
        )
    }, "")
    json <- sub("[.]rds$", ".json", rds)
    env <- new.env()
    env$sits_from_hf <- function(repo, file, type) series
    summary_file <- file.path(results_dir, "accuracy_evaluation_2018.csv")
    # a model of the old seed scheme: no round seed in its metadata
    meta <- jsonlite::read_json(json[[2]])
    meta$round_seed <- NULL
    jsonlite::write_json(meta, json[[2]], auto_unbox = TRUE, digits = NA)
    expect_error(eval(parse(script), envir = new.env(parent = env)), json[[2]], fixed = TRUE)
    expect_false(file.exists(summary_file))
    # a model of the round seed of another round
    meta$round_seed <- paper_round_seeds[[1L]]
    jsonlite::write_json(meta, json[[2]], auto_unbox = TRUE, digits = NA)
    expect_error(eval(parse(script), envir = new.env(parent = env)), json[[2]], fixed = TRUE)
    # the seeds of the paper: the run goes on to the count of the models
    meta$round_seed <- paper_round_seeds[[2L]]
    jsonlite::write_json(meta, json[[2]], auto_unbox = TRUE, digits = NA)
    expect_error(eval(parse(script), envir = new.env(parent = env)), "2 models.*3780")
    expect_false(file.exists(summary_file))
})

# One model of `method` in round 1 with its prediction, in the results folder
# of the current folder; gives the path of its metadata
one_scored_model <- function(method, meta = list()) {
    results_dir <- "./data/results/sbsr2027"
    task <- data.frame(experiment = 1L, round = 1L, percent = 1L, method = method)
    rds <- write_stand_in_prediction(
        file.path(results_dir, "predictions"), file.path(results_dir, "models"),
        task, 1:4, c("Pasture", "Pasture", "Cerrado", "Cerrado"), meta
    )
    sub("[.]rds$", ".json", rds)
}
# score_models.R on the stand-in points; the count of 3,780 models stops it
# after every check of the models has passed
score_env <- function() {
    env <- new.env()
    env$sits_from_hf <- function(repo, file, type) {
        tibble::tibble(
            id = 1:4, label = c("Pasture", "Pasture", "Cerrado", "Cerrado"), stratum = "tc11"
        )
    }
    env$download.file <- function(...) stop("these folders hold everything: no download")
    env
}
score_script <- function() {
    normalizePath(test_path("..", "..", "analysis", "sbsr2027", "score_models.R"))
}
summary_file <- file.path("data", "results", "sbsr2027", "accuracy_evaluation_2018.csv")

test_that("score_models.R stops on a model of an encoder that names another md5", {
    script <- score_script()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    encoder_md5 <- write_score_encoders()
    json <- one_scored_model("vicreg", list(encoder_md5 = encoder_md5[["vicreg"]]))
    run <- function() eval(parse(script), envir = new.env(parent = score_env()))
    expect_error(run(), "1 models.*3780")
    # the encoder pretrained again and the model trained on it
    meta <- jsonlite::read_json(json)
    meta$encoder_md5 <- "0123456789abcdef0123456789abcdef"
    jsonlite::write_json(meta, json, auto_unbox = TRUE, digits = NA)
    expect_error(run(), json, fixed = TRUE)
    # a model of an encoder that names none
    meta$encoder_md5 <- NULL
    jsonlite::write_json(meta, json, auto_unbox = TRUE, digits = NA)
    expect_error(run(), json, fixed = TRUE)
    expect_false(file.exists(summary_file))
})

test_that("score_models.R stops on a model of another draw when the draws folder exists", {
    script <- score_script()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    draw <- file.path("data", "results", "sbsr2027", "draws", "experiment-1", "round_01.csv")
    dir.create(dirname(draw), recursive = TRUE)
    utils::write.csv(
        data.frame(id = 1:4, percent = 1L, round_seed = paper_round_seeds[[1L]]), draw,
        row.names = FALSE
    )
    json <- one_scored_model("ts_mlp6", list(draw_md5 = unname(tools::md5sum(draw))))
    run <- function() eval(parse(script), envir = new.env(parent = score_env()))
    expect_error(run(), "1 models.*3780")
    # the model was trained on a draw of the old scheme
    meta <- jsonlite::read_json(json)
    meta$draw_md5 <- "0123456789abcdef0123456789abcdef"
    jsonlite::write_json(meta, json, auto_unbox = TRUE, digits = NA)
    expect_error(run(), json, fixed = TRUE)
    # its draw file is not in the folder
    meta$draw_md5 <- unname(tools::md5sum(draw))
    jsonlite::write_json(meta, json, auto_unbox = TRUE, digits = NA)
    unlink(draw)
    expect_error(run(), json, fixed = TRUE)
    expect_false(file.exists(summary_file))
})
