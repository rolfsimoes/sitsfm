# Reproducibility of the scripts of analysis/sbsr2027: each test takes two seeds
# and runs each seed twice; the same seed must give the same result, and the
# two seeds must give different results, or the seed would not reach the code.
# The seeds are the dates of the two root commits of sits: 1 Feb 2017 and
# 27 Jul 2017, the birthday of sits.
seeds <- c(1022017L, 27072017L)

# draw_samples.R defines draw_experiments(samples, seed, n_rounds), where
# samples carry id, their row in the labelled samples: a list with pool, the
# ids of the pool of experiment 1, and rounds, a data frame with experiment,
# round, id and percent of each sample of each round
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
