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
