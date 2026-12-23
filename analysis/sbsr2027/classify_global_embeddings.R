#
# Classify the 2018 evaluation points with MLP trained on the
# AlphaEarth and TESSERA global embeddings
#
library(sits)
#
# 1. Parameters of the classification
#
percents <- c(1, 5, 10, 15, 20, 25, 50, 75, 100)
results_dir <- "./data/results/sbsr2027"
methods <- c("ae_centre_y", "tessera_unit_y")
#
# 2. Read the draws of the training samples
#
draws <- utils::read.csv(file.path(results_dir, "draws.csv"))
#
# 3. Read the AlphaEarth and TESSERA vectors of the labelled samples
#
# vectors as the paper used them: AlphaEarth at the centre pixel of the
# label year (ae_centre_y), TESSERA divided by its L2 norm (tessera_unit_y)
samples_ae <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "train/cerrado-labelled-samples-alphaearth.parquet",
    type = "dataset"
)
samples_tessera <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "train/cerrado-labelled-samples-tessera.parquet",
    type = "dataset"
)
# same rows as the labelled samples, so the same ids as in draws.csv
samples_ae$id <- seq_len(nrow(samples_ae))
samples_tessera$id <- seq_len(nrow(samples_tessera))
#
# 4. Read the AlphaEarth and TESSERA vectors of the evaluation points
#
evaluation_ae <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "evaluation/cerrado-evaluation-2018-alphaearth.parquet",
    type = "dataset"
)
evaluation_tessera <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "evaluation/cerrado-evaluation-2018-tessera.parquet",
    type = "dataset"
)
inputs <- list(
    ae_centre_y = samples_ae,
    tessera_unit_y = samples_tessera
)
evaluation_inputs <- list(
    ae_centre_y = evaluation_ae,
    tessera_unit_y = evaluation_tessera
)
#
# 5. Train an MLP on each draw and classify the evaluation points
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
# 6. Save the predictions
#
utils::write.csv(
    predictions,
    file.path(results_dir, "predictions_global_embeddings.csv"),
    row.names = FALSE
)
