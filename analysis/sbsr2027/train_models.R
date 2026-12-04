# Train the models of the two experiments of the SBSR 2027 paper
#
library(sits)
library(sitsfm)
#
# Folders of the draws and the models, seed, training fractions in percent,
# number of rounds and methods
#
draws_dir <- "./data/results/sbsr2027/draws"
models_dir <- "./data/results/sbsr2027/models"
inputs_dir <- file.path(models_dir, "inputs")
seed <- 1524L
percents <- c(1L, 5L, 10L, 15L, 20L, 25L, 50L, 75L, 100L)
n_rounds <- 10
methods <- c(
    "btwins", "vicreg", "lejepa", "ts_mlp6", "ts_tempcnn6", "ae_centre_y", "tessera_unit_y"
)
#
# Bands the encoders were pre-trained on, which the series methods also
# use, and the AlphaEarth and TESSERA embeddings of the labelled samples
#
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
embeddings <- list(
    ae_centre_y = c(
        repo = "e-sensing/samples_cerrado_aef",
        file = "alphaearth_labelled_centre_y.parquet"
    ),
    tessera_unit_y = c(
        repo = "e-sensing/samples_cerrado_tessera",
        file = "tessera_labelled_unit_y.parquet"
    )
)
#
# 1. Check the GPU, since the MLP trained on the CPU does not give the same
#    models, and get the threads of torch
#
sbsr_require_gpu()
threads <- sbsr_threads()
#
# 2. Read the labelled samples from Hugging Face; id is the row number, as
#    in the draws
#
samples <- sits_from_hf(
    repo = "e-sensing/samples_cerrado",
    file = "labelled_samples_cerrado.parquet",
    type = "dataset"
)
samples$id <- seq_len(nrow(samples))
#
# 3. Train the tasks of each method: 2 experiments, 10 rounds, 9 fractions
#
tasks <- sbsr_tasks(percents, n_rounds, methods)
for (method in methods) {
    # the input of the method, built once and saved, so a resumed run
    # trains on the same input: the 6 bands, the samples encoded, or the
    # embeddings
    if (method %in% c("ts_mlp6", "ts_tempcnn6")) {
        input_file <- file.path(inputs_dir, "bands6.rds")
        input <- sbsr_saved(input_file, sits_select(samples, bands = bands6))
    } else if (method %in% c("btwins", "vicreg", "lejepa")) {
        encoder <- sbsr_saved(
            file.path(inputs_dir, paste0("encoder_", method, ".rds")),
            sits_from_hf(
                repo = "e-sensing/encoders_cerrado",
                file = paste0("ssl_", method, "_tcnn_model_2017_2024.rds"),
                type = "model"
            )
        )
        input_file <- file.path(inputs_dir, paste0("encoded_", method, ".rds"))
        input <- sbsr_saved(input_file, sbsr_same_samples(
            sits_encode(samples, encoder = encoder, gpu_memory = 80, batch_size = 1000 * 1000),
            samples
        ))
    } else {
        input_file <- file.path(inputs_dir, paste0(method, ".rds"))
        input <- sbsr_saved(input_file, sbsr_same_samples(
            sits_from_hf(
                repo = embeddings[[method]][["repo"]],
                file = embeddings[[method]][["file"]],
                type = "dataset"
            ),
            samples
        ))
    }
    input_md5 <- unname(tools::md5sum(input_file))
    for (i in which(tasks$method == method)) {
        task <- tasks[i, ]
        draw_file <- file.path(
            draws_dir,
            paste0("experiment-", task$experiment),
            sprintf("round_%02d.csv", task$round)
        )
        # a task whose model is saved, with the same input and draw, is
        # skipped, so a stopped run resumes
        identity <- sbsr_model_identity(
            task, seed, input_md5, unname(tools::md5sum(draw_file))
        )
        if (sbsr_model_done(models_dir, identity)) {
            next
        }
        # the samples of the fraction, and the seed of the round and
        # fraction, the same for every method and both experiments
        draw <- utils::read.csv(draw_file)
        train <- dplyr::filter(input, id %in% draw$id[draw$percent <= task$percent])
        model <- sits_train(
            samples = train,
            ml_method = sbsr_ml_method(
                method, seed = sbsr_task_seed(seed, task$round, task$percent)
            ),
            threads = threads
        )
        sbsr_save_model(model, models_dir, identity, n_train = nrow(train))
    }
}
