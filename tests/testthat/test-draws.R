test_that("draw_samples.R repeats the draws of the code of the paper", {
    script <- test_path("..", "..", "analysis", "sbsr2027", "draw_samples.R")
    skip_if_not(file.exists(script), "the scripts are not in the built package")
    skip_if_not(
        "seed" %in% names(formals(sits::sits_sample)),
        "sits_sample() has no seed"
    )
    script <- normalizePath(script)
    # known values, made by the code of the paper in another process
    known <- utils::read.csv(test_path("fixtures", "draws_stand_in.csv"))
    withr::local_dir(withr::local_tempdir())
    # the script reads the stand-in in place of the samples of Hugging Face
    env <- new.env()
    env$sits_from_hf <- function(...) stand_in_sits()
    stats::runif(1)
    before <- get(".Random.seed", envir = globalenv())
    source(script, local = env)
    expect_identical(get(".Random.seed", envir = globalenv()), before)
    draws_dir <- file.path("data", "results", "sbsr2027", "draws")
    pool <- utils::read.csv(file.path(draws_dir, "experiment-1", "pool.csv"))
    expect_identical(pool$id, known$id[known$round == 0L])
    for (e in 1:2) {
        for (r in 1:3) {
            want <- known[known$experiment == e & known$round == r, ]
            got <- utils::read.csv(file.path(
                draws_dir, paste0("experiment-", e),
                sprintf("round_%02d.csv", r)
            ))
            expect_identical(got$id, want$id)
            expect_identical(got$percent, want$percent)
        }
    }
    expect_length(list.files(draws_dir, recursive = TRUE), 21L)
})

test_that("each round has its own seed and the session generator is kept", {
    set.seed(7L)
    before <- get(".Random.seed", envir = globalenv())
    seeds <- sbsr_round_seeds(seed = 1524L, n_rounds = 3L)
    expect_identical(get(".Random.seed", envir = globalenv()), before)
    expect_length(seeds, 3L)
    expect_true(all(lengths(seeds) == 7L))
    expect_false(identical(seeds[[1]], seeds[[2]]))
    # the same seeds on every call, and other seeds from another seed
    expect_identical(sbsr_round_seeds(1524L, 3L), seeds)
    expect_false(identical(sbsr_round_seeds(1525L, 3L), seeds))
})

test_that("a csv is written whole, with no temporary file left", {
    dir <- withr::local_tempdir()
    file <- file.path(dir, "new", "x.csv")
    sbsr_write_csv(data.frame(id = 1:2), file)
    expect_identical(readLines(file), c("\"id\"", "1", "2"))
    expect_identical(list.files(dirname(file)), "x.csv")
})
