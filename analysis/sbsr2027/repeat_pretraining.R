# Repeat check of the pretraining on the GPU: 12,288 series, 2 epochs, 500 encoded;
# the same md5 of a file in two runs shows that the seed is enough. Not run for the paper.
#
library(sits)
source("analysis/sbsr2027/dataset.R", local = TRUE)
#
# The time and the repeat count only on the GPU, where the encoders are trained
#
has_torch <- requireNamespace("torch", quietly = TRUE)
message(
    "torch ", if (has_torch) utils::packageVersion("torch") else "not installed",
    ", CUDA ", has_torch && torch::cuda_is_available(),
    ", CUDA_VISIBLE_DEVICES ", Sys.getenv("CUDA_VISIBLE_DEVICES", "unset")
)
if (!has_torch || !torch::cuda_is_available()) {
    stop("torch sees no GPU, so the repeat would be that of the CPU", call. = FALSE)
}
#
# Folder of the embeddings, methods, seeds (the seed of the paper and another
# one, as control), epochs and number of series
#
repeat_dir <- "./data/results/sbsr2027/repeat"
methods <- c("btwins", "vicreg", "lejepa")
seeds <- c(27072017L, 1022017L)
epochs <- 2L
# the validation part (20%) must fill one batch of 2,048, since luz may drop an incomplete batch
n_train <- 12288L
n_encode <- 500L
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
#
# 1. The functions of pretrain_encoders.R, without running it
#
functions <- new.env(parent = globalenv())
for (x in parse("analysis/sbsr2027/pretrain_encoders.R", keep.source = FALSE)) {
    is_function <- is.call(x) && as.character(x[[1L]]) %in% c("<-", "=") &&
        is.name(x[[2L]]) && is.call(x[[3L]]) &&
        identical(x[[3L]][[1L]], as.name("function"))
    if (is_function) eval(x, functions)
}
functions$check_sits()
#
# 2. Read the pretraining set once; the count must be that of the paper
#
samples <- sits_from_hf(
    repo = dataset_repo,
    file = pretrain_file,
    type = "dataset"
)
message(sprintf("the pretraining set has %d series", nrow(samples)))
samples <- sits_select(samples[seq_len(n_train), ], bands = bands6)
train <- samples
to_encode <- samples[seq_len(n_encode), ]
#
# 3. Pretrain and encode; the embeddings are written with 17 digits, so the
#    md5 of the file holds every bit
#
dir.create(repeat_dir, recursive = TRUE, showWarnings = FALSE)
for (method in methods) {
    for (seed in seeds) {
        started <- Sys.time()
        encoder <- sits_pre_train(train, functions$ssl_method(method, seed, epochs))
        message(sprintf(
            "%s seed %d: pretrained in %.0f s", method, seed,
            as.numeric(difftime(Sys.time(), started, units = "secs"))
        ))
        encoded <- sits_encode(
            to_encode, encoder = encoder, gpu_memory = 80, batch_size = 1000 * 1000
        )
        # each series holds one row with the embedding columns
        values <- do.call(rbind, lapply(encoded$time_series, function(ts) {
            as.numeric(unlist(ts[, setdiff(names(ts), "Index")]))
        }))
        stopifnot(nrow(values) == n_encode)
        lines <- c(
            paste(c("id", sprintf("E%02d", seq_len(ncol(values)))), collapse = ","),
            vapply(seq_len(nrow(values)), function(i) {
                paste(c(i, sprintf("%.17g", values[i, ])), collapse = ",")
            }, "")
        )
        file <- file.path(repeat_dir, sprintf("embeddings_%s_%d.csv", method, seed))
        writeLines(lines, paste0(file, ".tmp"))
        file.rename(paste0(file, ".tmp"), file)
    }
}
