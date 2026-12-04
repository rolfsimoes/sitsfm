# Accuracy of the models of the SBSR 2027 paper at the evaluation points of
# 2018
#
library(sits)
library(sitsfm)
#
# Folders of the results, the models and the predictions, and the files of
# the evaluation points
#
results_dir <- "./data/results/sbsr2027"
models_dir <- file.path(results_dir, "models")
predictions_dir <- file.path(results_dir, "predictions")
points_file <- file.path(results_dir, "evaluation_2018_points.csv")
areas_file <- file.path(results_dir, "terraclass_areas_2018.csv")
series_file <- file.path(results_dir, "evaluation_2018_series.parquet")
vectors_files <- c(
    ae_centre_y = file.path(results_dir, "evaluation_2018_alphaearth.parquet"),
    tessera_unit_y = file.path(results_dir, "evaluation_2018_tessera.parquet")
)
#
# Training fractions in percent, number of rounds, methods, and the bands of
# the series methods
#
percents <- c(1L, 5L, 10L, 15L, 20L, 25L, 50L, 75L, 100L)
n_rounds <- 10
methods <- c(
    "btwins", "vicreg", "lejepa", "ts_mlp6", "ts_tempcnn6", "ae_centre_y", "tessera_unit_y"
)
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
#
# 1. Read the evaluation points and list the models
#
points <- utils::read.csv(points_file, colClasses = c(
    id = "integer", class_map = "character", class_reference = "character"
))
tasks <- sbsr_tasks(percents, n_rounds, methods)
#
# 2. Find the saved models with no predictions, or trained again since
#
todo <- sbsr_to_predict(tasks, models_dir, predictions_dir)
#
# 3. Predict them on the GPU, where they were trained. The input of a
#    method is its vectors, the 6 bands of the series, or the series
#    encoded with the encoder of the training
#
sbsr_require_gpu(nrow(todo))
threads <- sbsr_threads()
for (method in unique(todo$method)) {
    if (method %in% names(vectors_files)) {
        input <- sbsr_vector_samples(
            method, arrow::read_parquet(vectors_files[[method]]), points
        )
    } else {
        input <- sbsr_check_points(sits_from_parquet(series_file), points)
        if (method %in% c("ts_mlp6", "ts_tempcnn6")) {
            input <- sits_select(input, bands = bands6)
        } else {
            encoder <- readRDS(file.path(models_dir, "inputs", paste0("encoder_", method, ".rds")))
            input <- sits_encode(
                input, encoder = encoder, threads = threads,
                gpu_memory = 80, batch_size = 1000 * 1000
            )
        }
    }
    for (i in which(todo$method == method)) {
        model <- readRDS(sbsr_model_files(models_dir, todo[i, ])$rds)
        classified <- sits_classify(
            input, ml_model = model, threads = threads,
            gpu_memory = 80, batch_size = 1000 * 1000, progress = FALSE
        )
        sbsr_write_predictions(
            classified, points, sbsr_prediction_file(predictions_dir, todo[i, ])
        )
    }
}
#
# 4. Score each model with predictions: accuracy, stratified accuracy, and
#    macro and weighted F1
#
scored <- tasks[file.exists(sbsr_prediction_file(predictions_dir, tasks)), ]
predictions <- sbsr_read_predictions(scored, predictions_dir, points$id)
evaluation <- sbsr_evaluation(
    scored, predictions, points, utils::read.csv(areas_file)
)
sbsr_write_csv(evaluation, file.path(results_dir, "accuracy_evaluation_2018.csv"))
