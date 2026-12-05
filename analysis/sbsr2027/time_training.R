# Time of train_models.R at the fractions of 1% and 100% of round 1, which
# decides if the training needs to resume after a failure (PLAN.md, 5 Dec 2026)
#
library(sits)
#
# The time counts only on the GPU, where the models are trained
#
has_torch <- requireNamespace("torch", quietly = TRUE)
message(
    "torch ", if (has_torch) utils::packageVersion("torch") else "not installed",
    ", CUDA ", has_torch && torch::cuda_is_available(),
    ", CUDA_VISIBLE_DEVICES ", Sys.getenv("CUDA_VISIBLE_DEVICES", "unset")
)
if (!has_torch || !torch::cuda_is_available()) {
    stop("torch sees no GPU, so the time would be that of the CPU", call. = FALSE)
}
#
# 1. The draws of the paper, which train_models.R reads
#
started <- Sys.time()
source("analysis/sbsr2027/draw_samples.R", local = new.env())
message(sprintf(
    "draws written in %.0f s", as.numeric(difftime(Sys.time(), started, units = "secs"))
))
#
# 2. train_models.R with the fractions of 1% and 100% of one round and its
#    own models folder, so the timed code is the code of the paper
#
lines <- readLines("analysis/sbsr2027/train_models.R")
timing_dir <- "./data/results/sbsr2027/timing"
settings <- c(
    percents = "percents <- c(1L, 100L)", n_rounds = "n_rounds <- 1L",
    models_dir = sprintf("models_dir <- \"%s\"", timing_dir)
)
for (name in names(settings)) {
    at <- grep(paste0("^", name, " <- "), lines)
    if (length(at) != 1L) {
        stop("train_models.R has not one line that sets ", name, call. = FALSE)
    }
    lines[[at]] <- settings[[name]]
}
# a model left by an earlier timing would be skipped and not timed
unlink(timing_dir, recursive = TRUE)
started <- Sys.time()
eval(parse(text = lines), envir = new.env(parent = globalenv()))
message(sprintf(
    "28 models trained in %.0f s with their inputs",
    as.numeric(difftime(Sys.time(), started, units = "secs"))
))
