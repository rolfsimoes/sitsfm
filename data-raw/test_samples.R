# Makes inst/extdata/sbsr2027/test_samples.rds, the labelled samples of the
# tests: 7 samples of each of the 11 classes in each of the 4 label years
# (308), drawn from the 110,044 labelled samples of Hugging Face with the
# seed 27072017, the birthday of sits. Each keeps id, its row in the labelled
# samples, which links it to its AlphaEarth and TESSERA embeddings. It loads
# every labelled sample, so it runs where there is memory for them.
#
#   Rscript data-raw/test_samples.R
library(sits)
seed <- 27072017L
per_group <- 7L
file <- "inst/extdata/sbsr2027/test_samples.rds"

samples <- sits_from_hf(
    repo = "e-sensing/samples_cerrado",
    file = "labelled_samples_cerrado.parquet",
    type = "dataset"
)
samples$id <- seq_len(nrow(samples))
year <- as.integer(format(as.Date(samples$end_date), "%Y"))
# the counts of the paper, so that another file is not taken for this one
stopifnot(
    nrow(samples) == 110044L,
    identical(as.integer(table(year)), c(36949L, 25076L, 24061L, 23958L)),
    length(unique(samples$label)) == 11L
)

# per label year, the first samples of each class after a shuffle of the
# whole class, as the draws of the experiments take them
picked <- lapply(sort(unique(year)), function(y) {
    s <- sits_sample(samples[year == y, ], frac = 1, oversample = FALSE, seed = seed)
    rank <- stats::ave(seq_len(nrow(s)), s$label, FUN = seq_along)
    s[rank <= per_group, ]
})
test_samples <- dplyr::bind_rows(picked)
test_samples <- test_samples[order(test_samples$id), ]
class(test_samples) <- class(samples)
stopifnot(
    nrow(test_samples) == per_group * 11L * 4L,
    !anyDuplicated(test_samples$id)
)

# written under a temporary name, so a stopped run leaves no partial file
dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
saveRDS(test_samples, paste0(file, ".tmp"))
file.rename(paste0(file, ".tmp"), file)
cat("test samples:", nrow(test_samples), "md5", unname(tools::md5sum(file)), "\n")
print(table(test_samples$label, format(as.Date(test_samples$end_date), "%Y")))
