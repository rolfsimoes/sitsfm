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
