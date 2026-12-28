#
# Classify the 2018 evaluation points with MLP trained on the
# embeddings of the Barlow Twins, VICReg and LeJEPA regional encoders
#
library(sits)
#
# 1. Parameters of the classification
#
percents <- c(1, 5, 10, 15, 20, 25, 50, 75, 100)
results_dir <- "./data/results/sbsr2027"
methods <- c("btwins", "vicreg", "lejepa")
#
# 2. Read the draws of the training samples
#
draws <- utils::read.csv(file.path(results_dir, "draws.csv"))
#
# 3. Read the labelled samples and the evaluation points
#
samples <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "train/cerrado-labelled-samples.parquet",
    type = "dataset"
)
# the id of a sample is its row in the file, as in draws.csv
samples$id <- seq_len(nrow(samples))
evaluation <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "evaluation/cerrado-evaluation-2018.parquet",
    type = "dataset"
)
#
# 4. Read the regional encoders of the paper, saved on Hugging Face
#
encoders <- list(
    btwins = sits_from_hf(
        repo = "rolfsimoes/encoders-cerrado-sbsr2027",
        file = "ssl_btwins_tcnn_model_2017_2024.rds",
        type = "model"
    ),
    vicreg = sits_from_hf(
        repo = "rolfsimoes/encoders-cerrado-sbsr2027",
        file = "ssl_vicreg_tcnn_model_2017_2024.rds",
        type = "model"
    ),
    lejepa = sits_from_hf(
        repo = "rolfsimoes/encoders-cerrado-sbsr2027",
        file = "ssl_lejepa_tcnn_model_2017_2024.rds",
        type = "model"
    )
)
#
# 5. Encode the samples and the evaluation points with each encoder
#
inputs <- purrr::map(encoders[methods], function(encoder) {
    sits_encode(
        data = samples,
        encoder = encoder
    )
})
evaluation_inputs <- purrr::map(encoders[methods], function(encoder) {
    sits_encode(
        data = evaluation,
        encoder = encoder
    )
})
#
# 6. Train an MLP on each draw and classify the evaluation points
#
predictions <- tidyr::expand_grid(
    experiment = c(1, 2),
    round = sort(unique(draws$round)),
    percent = percents,
    method = methods
) |>
    purrr::pmap(function(experiment, round, percent, method) {
        draw <- draws[draws$experiment == experiment & draws$round == round, ]
        seed <- draw$seed[[1]]
        train_ids <- draw$id[draw$percent <= percent]
        train_samples <- dplyr::filter(
            inputs[[method]],
            id %in% train_ids
        )
        model <- sits_train(
            samples = train_samples,
            ml_method = sits_mlp(
                seed = seed
            )
        )
        classified <- sits_classify(
            data = evaluation_inputs[[method]],
            ml_model = model
        )
        data.frame(
            experiment = experiment,
            round = round,
            seed = seed,
            percent = percent,
            method = method,
            n_train = nrow(train_samples),
            id = classified$id,
            predicted = purrr::map_chr(classified$predicted, function(pred) {
                pred$class[[1]]
            })
        )
    }) |>
    purrr::list_rbind()
#
# 7. Save the predictions
#
utils::write.csv(
    predictions,
    file.path(results_dir, "predictions_ssl_embeddings.csv"),
    row.names = FALSE
)
