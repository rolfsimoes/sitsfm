# Draw the training samples of the two experiments of the SBSR 2027 paper
#
library(sits)
source("analysis/sbsr2027/dataset.R", local = TRUE)
#
# Folder of the draws, training fractions in percent, number of rounds and
# the seed of the paper
#
draws_dir <- "./data/results/sbsr2027/draws"
percents <- c(1L, 5L, 10L, 15L, 20L, 25L, 50L, 75L, 100L)
n_rounds <- 10L
seed <- 27072017L # 27 Jul 2017, the first commit of the sits that continues today
#
# Functions of this script
#
# The version number alone does not tell the sits of the paper: the sits of
# the paper is 2.0.0 with its last internal function, `.torch_threads_settable`
check_sits <- function(ns = asNamespace("sits"),
                       version = utils::packageVersion("sits")) {
    if (version == "2.0.0" &&
        exists(".torch_threads_settable", envir = ns, inherits = FALSE)) {
        return(TRUE)
    }
    stop(
        "this script needs sits 2.0.0 with the internal function ",
        ".torch_threads_settable(); the installed sits is ", version,
        call. = FALSE
    )
}
# Samples of a class of n samples at p percent of its pool: the floor of the
# fraction, raised to 6, or to n when the class has fewer than 6
fraction_size <- function(n, p) {
    pmax((as.integer(n) * p) %/% 100L, pmin(6L, as.integer(n)))
}
# One shuffle of each whole class; the rank of a sample in its class gives
# the smallest fraction that holds it, so the fractions of a round nest
ranked <- function(samples, seed) {
    s <- sits_sample(samples, frac = 1, oversample = FALSE, seed = seed)
    s$rank <- stats::ave(seq_len(nrow(s)), s$label, FUN = seq_along)
    s
}
# The seeds of the rounds: n_rounds numbers from 1 to 100000 drawn after
# set.seed(seed); the generator of the session is kept
round_seeds <- function(seed, n_rounds) {
    old_kind <- RNGkind()
    old_seed <- if (exists(".Random.seed", envir = globalenv())) {
        get(".Random.seed", envir = globalenv())
    }
    on.exit({
        RNGkind(old_kind[[1L]], old_kind[[2L]], old_kind[[3L]])
        if (is.null(old_seed)) {
            rm(".Random.seed", envir = globalenv())
        } else {
            assign(".Random.seed", old_seed, envir = globalenv())
        }
    })
    set.seed(seed, kind = "Mersenne-Twister", normal.kind = "Inversion",
        sample.kind = "Rejection")
    sample.int(100000L, n_rounds)
}
# The pool of experiment 1 and the fractions of each round of both
# experiments. samples carry id, their row in the labelled samples. The pool
# takes the seed; round r takes the seed r of round_seeds(), which each row of
# the round names. The generator of the session is left as it was.
draw_experiments <- function(samples, seed, n_rounds, percents = c(1L, 5L,
                                 10L, 15L, 20L, 25L, 50L, 75L, 100L)) {
    seeds <- round_seeds(seed, n_rounds)
    year <- as.integer(format(as.Date(samples$end_date), "%Y"))
    # experiment 2 leaves 2018 out; experiment 1 takes, among all years, as
    # many samples of each class as experiment 2 has
    sizes_2 <- table(samples$label[year != 2018L])
    s <- ranked(samples, seed)
    pool <- sort(s$id[s$rank <= as.integer(sizes_2[s$label])])
    pools <- list(samples$id %in% pool, year != 2018L)
    rounds <- list()
    for (experiment in 1:2) {
        for (round in seq_len(n_rounds)) {
            s <- ranked(samples[pools[[experiment]], ], seeds[[round]])
            n <- as.integer(table(s$label)[s$label])
            # the first fraction whose size reaches the rank of the sample
            reach <- vapply(percents, function(p) s$rank <= fraction_size(n, p),
                logical(nrow(s)))
            s$percent <- percents[max.col(reach, ties.method = "first")]
            s <- s[order(s$id), ]
            rounds[[length(rounds) + 1L]] <- data.frame(experiment = experiment,
                round = round, id = s$id, percent = s$percent,
                round_seed = seeds[[round]])
        }
    }
    list(pool = pool, rounds = do.call(rbind, rounds))
}
# A csv written under a temporary name, so a stopped run leaves no part of it
write_csv <- function(x, file) {
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    utils::write.csv(x, paste0(file, ".tmp"), row.names = FALSE)
    file.rename(paste0(file, ".tmp"), file)
}
# The pool, and one file per round with id, the smallest fraction that holds
# the sample and the seed of the round, which train_models.R checks
write_rounds <- function(draws, dir) {
    write_csv(data.frame(id = draws$pool), file.path(dir, "experiment-1", "pool.csv"))
    for (experiment in unique(draws$rounds$experiment)) {
        for (round in unique(draws$rounds$round)) {
            x <- draws$rounds[draws$rounds$experiment == experiment &
                draws$rounds$round == round, c("id", "percent", "round_seed")]
            write_csv(x, file.path(dir, paste0("experiment-", experiment),
                sprintf("round_%02d.csv", round)))
        }
    }
}
check_sits()
#
# 1. Read the labelled samples from Hugging Face; id is the row number
#
samples <- sits_from_hf(
    repo = dataset_repo,
    file = samples_file,
    type = "dataset"
)
samples$id <- seq_len(nrow(samples))
# the counts of the paper, so that another file is not taken for this one
year <- as.integer(format(as.Date(samples$end_date), "%Y"))
stopifnot(
    nrow(samples) == 110044L,
    identical(as.integer(table(year)), c(36949L, 25076L, 24061L, 23958L))
)
#
# 2. Draw the pool of experiment 1 and the rounds of both experiments
#
draws <- draw_experiments(samples, seed = seed, n_rounds = n_rounds,
    percents = percents)
#
# 3. Write the pool and one file per round: id, the smallest fraction that
#    holds the sample, and the seed of the round
#
write_rounds(draws, draws_dir)
