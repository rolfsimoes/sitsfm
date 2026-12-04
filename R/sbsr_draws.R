#' @title Seeds of the rounds of the experiments
#' @name sbsr_round_seeds
#' @description Round r gets the r-th random stream after `seed`, so the
#' draws of a round do not depend on the other rounds. These are the seeds of
#' the draws of the paper. The generator of the session is left as it was.
#' @param seed Seed of the experiments.
#' @param n_rounds Number of rounds.
#' @return A list with one seed per round, each a L'Ecuyer-CMRG state for the
#' `seed` argument of `sits::sits_sample()`.
sbsr_round_seeds <- function(seed, n_rounds) {
    if (!exists(".Random.seed", envir = globalenv())) {
        set.seed(NULL)
    }
    old_seed <- get(".Random.seed", envir = globalenv())
    old_kind <- RNGkind()
    on.exit({
        RNGkind(old_kind[[1]], old_kind[[2]], old_kind[[3]])
        assign(".Random.seed", old_seed, envir = globalenv())
    })
    set.seed(seed, kind = "L'Ecuyer-CMRG")
    stream <- get(".Random.seed", envir = globalenv())
    seeds <- vector("list", n_rounds)
    for (round in seq_len(n_rounds)) {
        stream <- parallel::nextRNGStream(stream)
        seeds[[round]] <- stream
    }
    seeds
}

#' @title Seed of the training of a task
#' @name sbsr_task_seed
#' @description The training at `percent` in round `round` takes the
#' substream `percent` of the stream of the round, the same for every method
#' and both experiments, so a task depends only on its round and fraction.
#' These are the seeds of the models of the paper. The generator of the
#' session is left as it was.
#' @param seed Seed of the experiments.
#' @param round Round of the task.
#' @param percent Training fraction of the task, in percent.
#' @return A L'Ecuyer-CMRG state for the `seed` argument of
#' `sits::sits_mlp()` and `sits::sits_tempcnn()`.
sbsr_task_seed <- function(seed, round, percent) {
    stream <- sbsr_round_seeds(seed = seed, n_rounds = round)[[round]]
    for (i in seq_len(percent)) {
        stream <- parallel::nextRNGSubStream(stream)
    }
    stream
}

#' @title Write a csv file whole
#' @name sbsr_write_csv
#' @description Writes under a temporary name and renames at the end, so a
#' stopped run leaves no partial file. Creates the folder if needed.
#' @param x Data frame.
#' @param file Path of the csv file.
#' @return The path, invisibly.
sbsr_write_csv <- function(x, file) {
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(file, ".tmp")
    utils::write.csv(x, tmp, row.names = FALSE)
    file.rename(tmp, file)
    invisible(file)
}
