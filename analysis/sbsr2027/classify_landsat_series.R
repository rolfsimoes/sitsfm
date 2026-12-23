#
# Classify the 2018 evaluation points with TempCNN and MLP
# trained on the 6 Landsat bands
#
library(sits)
#
# 1. Parameters of the classification
#
percents <- c(1, 5, 10, 15, 20, 25, 50, 75, 100)
results_dir <- "./data/results/sbsr2027"
methods <- c("ts_tempcnn6", "ts_mlp6")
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
# 4. Select the 6 Landsat bands, the input of both methods
#
bands <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
samples_6 <- sits_select(
    data = samples,
    bands = bands
)
evaluation_6 <- sits_select(
    data = evaluation,
    bands = bands
)
inputs <- list(
    ts_tempcnn6 = samples_6,
    ts_mlp6 = samples_6
)
evaluation_inputs <- list(
    ts_tempcnn6 = evaluation_6,
    ts_mlp6 = evaluation_6
)
#
# 5. Train each method on each draw and classify the evaluation points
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
            ml_method = switch(method,
                ts_tempcnn6 = sits_tempcnn(
                    batch_size = 128,
                    seed = seed
                ),
                ts_mlp6 = sits_mlp(
                    seed = seed
                )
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
# 6. Save the predictions
#
utils::write.csv(
    predictions,
    file.path(results_dir, "predictions_landsat_series.csv"),
    row.names = FALSE
)
