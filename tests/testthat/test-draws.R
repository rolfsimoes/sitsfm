# The draws of draw_samples.R on the 308 test samples: 7 samples of each of
# 11 classes in each of the label years 2018, 2020, 2022 and 2024. The known
# sizes are worked out by hand from the rule of the paper: the floor of the
# fraction of the class, raised to 6.
percents <- c(1L, 5L, 10L, 15L, 20L, 25L, 50L, 75L, 100L)

test_samples <- function() {
    readRDS(system.file("extdata", "sbsr2027", "test_samples.rds", package = "sitsfm"))
}

test_that("the size of a fraction is its floor, raised to 6 or to the class", {
    fns <- script_functions("draw_samples.R")
    expect_identical(fns$fraction_size(21L, percents),
        c(6L, 6L, 6L, 6L, 6L, 6L, 10L, 15L, 21L))
    # a class of fewer than 6 samples enters whole at every fraction
    expect_identical(fns$fraction_size(5L, c(1L, 100L)), c(5L, 5L))
    expect_identical(fns$fraction_size(1000L, c(1L, 5L, 75L)), c(10L, 50L, 750L))
})

test_that("the pools have the class sizes of experiment 2", {
    fns <- script_functions("draw_samples.R")
    samples <- test_samples()
    year <- format(as.Date(samples$end_date), "%Y")
    draws <- fns$draw_experiments(samples, seed = 1524L, n_rounds = 2L)
    # experiment 2 leaves 2018 out: 21 of each class; experiment 1 takes as
    # many of each class from all four years
    pool_1 <- samples[samples$id %in% draws$pool, ]
    expect_identical(length(draws$pool), 231L)
    expect_false(anyDuplicated(draws$pool) > 0L)
    expect_true(all(draws$pool %in% samples$id))
    expect_true(all(table(pool_1$label) == 21L))
    for (round in 1:2) {
        r1 <- draws$rounds[draws$rounds$experiment == 1L & draws$rounds$round == round, ]
        r2 <- draws$rounds[draws$rounds$experiment == 2L & draws$rounds$round == round, ]
        expect_identical(sort(r1$id), sort(draws$pool))
        expect_identical(sort(r2$id), sort(samples$id[year != "2018"]))
    }
})

test_that("each class of a round has the known size at every fraction", {
    fns <- script_functions("draw_samples.R")
    samples <- test_samples()
    draws <- fns$draw_experiments(samples, seed = 1524L, n_rounds = 3L)
    rounds <- merge(draws$rounds, samples[c("id", "label")], by = "id")
    expect_identical(nrow(rounds), nrow(draws$rounds))
    expect_true(all(rounds$percent %in% percents))
    # samples of a class at or below each fraction, the same for all classes
    known <- c(6L, 6L, 6L, 6L, 6L, 6L, 10L, 15L, 21L)
    for (e in 1:2) {
        for (r in 1:3) {
            x <- rounds[rounds$experiment == e & rounds$round == r, ]
            for (label in unique(samples$label)) {
                got <- vapply(percents, function(p) {
                    sum(x$label == label & x$percent <= p)
                }, integer(1L))
                expect_identical(got, known,
                    label = paste("experiment", e, "round", r, label))
            }
        }
    }
})

test_that("a class of fewer than 6 samples enters whole at every fraction", {
    fns <- script_functions("draw_samples.R")
    samples <- test_samples()
    year <- format(as.Date(samples$end_date), "%Y")
    # Water keeps its 7 samples of 2018 and 2, 2 and 1 of the later years, so
    # experiment 2 has 5 of it, and experiment 1 takes 5 of its 12
    water <- which(samples$label == "Water")
    keep <- c(water[year[water] == "2018"],
        water[year[water] == "2020"][1:2], water[year[water] == "2022"][1:2],
        water[year[water] == "2024"][1L])
    samples <- samples[c(which(samples$label != "Water"), keep), ]
    draws <- fns$draw_experiments(samples, seed = 1524L, n_rounds = 2L)
    rounds <- merge(draws$rounds, samples[c("id", "label")], by = "id")
    for (e in 1:2) {
        for (r in 1:2) {
            x <- rounds[rounds$experiment == e & rounds$round == r & rounds$label == "Water", ]
            got <- vapply(percents, function(p) sum(x$percent <= p), integer(1L))
            expect_identical(got, rep(5L, 9L), label = paste("experiment", e, "round", r))
        }
    }
})

test_that("each round draws its own fractions", {
    fns <- script_functions("draw_samples.R")
    draws <- fns$draw_experiments(test_samples(), seed = 1524L, n_rounds = 3L)
    pick <- function(e, r) {
        x <- draws$rounds[draws$rounds$experiment == e & draws$rounds$round == r, ]
        x$id[x$percent == 1L]
    }
    for (e in 1:2) {
        expect_false(identical(pick(e, 1L), pick(e, 2L)))
        expect_false(identical(pick(e, 2L), pick(e, 3L)))
    }
    # one more round leaves the pool and the earlier rounds as they were
    more <- fns$draw_experiments(test_samples(), seed = 1524L, n_rounds = 4L)
    expect_identical(more$pool, draws$pool)
    earlier <- more$rounds[more$rounds$round <= 3L, ]
    rownames(earlier) <- NULL
    rownames(draws$rounds) <- NULL
    expect_identical(earlier, draws$rounds)
})

test_that("30 rounds keep the seeds and the draws of the first 10", {
    fns <- script_functions("draw_samples.R")
    # the seeds of 10 rounds are in the fixture, made in another process
    expect_identical(fns$round_seeds(27072017L, 30L)[1:10], paper_round_seeds)
    ten <- fns$draw_experiments(test_samples(), seed = 27072017L, n_rounds = 10L)
    thirty <- fns$draw_experiments(test_samples(), seed = 27072017L, n_rounds = 30L)
    expect_identical(thirty$pool, ten$pool)
    first <- thirty$rounds[thirty$rounds$round <= 10L, ]
    rownames(first) <- NULL
    rownames(ten$rounds) <- NULL
    expect_identical(first, ten$rounds)
    expect_identical(max(thirty$rounds$round), 30L)
})

test_that("round r shuffles its training set with the seed of round r", {
    fns <- script_functions("draw_samples.R")
    samples <- test_samples()
    year <- format(as.Date(samples$end_date), "%Y")
    draws <- fns$draw_experiments(samples, seed = 27072017L, n_rounds = 2L)
    # the seeds of the rounds, known from base R in another process
    known <- utils::read.csv(test_path("fixtures", "round_seeds.csv"))
    round_seed <- known$round_seed[known$seed == 27072017L]
    sets <- list(samples[samples$id %in% draws$pool, ], samples[year != "2018", ])
    for (e in 1:2) {
        for (r in 1:2) {
            s <- sits::sits_sample(sets[[e]], frac = 1, oversample = FALSE,
                seed = round_seed[[r]])
            rank <- stats::ave(seq_len(nrow(s)), s$label, FUN = seq_along)
            # every class has 21 samples, so 1% takes the first 6 of each
            x <- draws$rounds[draws$rounds$experiment == e & draws$rounds$round == r, ]
            expect_identical(sort(x$id[x$percent == 1L]), sort(s$id[rank <= 6L]),
                label = paste("experiment", e, "round", r))
        }
    }
})

test_that("a csv is written whole, with no temporary file left", {
    fns <- script_functions("draw_samples.R")
    dir <- withr::local_tempdir()
    file <- file.path(dir, "new", "x.csv")
    fns$write_csv(data.frame(id = 1:2), file)
    expect_identical(readLines(file), c("\"id\"", "1", "2"))
    expect_identical(list.files(dirname(file)), "x.csv")
})
