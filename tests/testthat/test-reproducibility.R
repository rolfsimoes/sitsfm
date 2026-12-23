# Reproducibility of the scripts of analysis/sbsr2027: each test takes two seeds
# and runs each seed twice; the same seed must give the same result, and the
# two seeds must give different results, or the seed would not reach the code.
# The seeds are the dates of the two root commits of sits: 1 Feb 2017 and
# 27 Jul 2017, the birthday of sits.
seeds <- c(1022017L, 27072017L)

# draw_samples.R defines draw_experiments(samples, seed, n_rounds), where
# samples carry id, their row in the labelled samples: a list with pool, the
# ids of the pool of experiment 1, and rounds, a data frame with experiment,
# round, id, percent and round_seed of each sample of each round
test_that("the draws repeat with the same seed and differ between seeds", {
    fns <- script_functions("draw_samples.R")
    expect_true(is.function(fns$draw_experiments),
        label = "draw_samples.R defines draw_experiments()")
    if (!is.function(fns$draw_experiments)) return()
    # 308 of the labelled samples, made by data-raw/test_samples.R
    samples <- readRDS(system.file("extdata", "sbsr2027", "test_samples.rds",
        package = "sitsfm"))
    draw <- function(seed) {
        fns$draw_experiments(samples, seed = seed, n_rounds = 3L)
    }
    # a draw leaves the generator of the session as it was
    set.seed(7L)
    before <- get(".Random.seed", envir = globalenv())
    draw(seeds[[1L]])
    expect_identical(get(".Random.seed", envir = globalenv()), before)
    runs <- lapply(seeds, function(seed) {
        first <- draw(seed)
        # the generator of the session moves between the two runs, so a draw
        # that read it in place of its seed would not repeat
        stats::runif(3L)
        expect_identical(draw(seed), first, label = paste("second run of seed", seed))
        first
    })
    expect_false(identical(runs[[1L]]$pool, runs[[2L]]$pool),
        label = "identical pools of the two seeds")
    expect_false(identical(runs[[1L]]$rounds, runs[[2L]]$rounds),
        label = "identical rounds of the two seeds")
})

# train_models.R defines round_seeds(seed, n_rounds) and
# ml_method(method, seed). Each method trains on the 308 test samples and
# predicts them; the result is the matrix of class probabilities. The MLP
# must repeat exactly; TempCNN does not repeat on the GPU, so it passes within
# a tolerance, in percentage points of probability. That tolerance is
# provisional until the difference is measured with this sits (PLAN.md, open
# point 9).
tolerance_pp <- c(ts_mlp6 = 0, ts_tempcnn6 = 1)

test_that("the training repeats with the same seed and differs between seeds", {
    skip_if_not(
        requireNamespace("torch", quietly = TRUE) && torch::cuda_is_available(),
        "the models reproduce only on a GPU"
    )
    fns <- script_functions("train_models.R")
    samples <- readRDS(system.file("extdata", "sbsr2027", "test_samples.rds",
        package = "sitsfm"))
    input <- sits::sits_select(samples,
        bands = c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22"))
    probabilities <- function(method, seed) {
        model <- sits::sits_train(input,
            ml_method = fns$ml_method(method, fns$round_seeds(seed, 1L)[[1L]]))
        predicted <- sits::sits_classify(data = input, ml_model = model,
            multicores = 1L, progress = FALSE)
        do.call(rbind, lapply(predicted$predicted, function(p) {
            as.matrix(p[setdiff(names(p), c("from", "to", "class"))])
        }))
    }
    for (method in names(tolerance_pp)) {
        tolerance <- tolerance_pp[[method]]
        runs <- lapply(seeds, function(seed) {
            first <- probabilities(method, seed)
            second <- probabilities(method, seed)
            difference <- 100 * max(abs(first - second))
            message(sprintf(
                "%s, seed %d: largest difference of probability between two runs %.4f pp; provisional tolerance %.4f pp, not yet measured on a GPU",
                method, seed, difference, tolerance
            ))
            expect_true(difference <= tolerance, label = sprintf(
                "%s is not reproducible on the GPU with seed %d: two runs differ by %.4f pp of probability, above the provisional tolerance of %.4f pp, not yet measured on a GPU",
                method, seed, difference, tolerance
            ))
            first
        })
        between <- 100 * max(abs(runs[[1L]] - runs[[2L]]))
        expect_true(between > tolerance, label = sprintf(
            "%s gives the same probabilities with seeds %d and %d (largest difference %.4f pp)",
            method, seeds[[1L]], seeds[[2L]], between
        ))
    }
})
