# Intervals behind the comparisons of the SBSR 2027 paper: a paired bootstrap
# of the macro F1 over the evaluation points and over the rounds
#
library(sitsfm)
#
# Folder of the results, predictions of the models and evaluation points
#
results_dir <- "./data/results/sbsr2027"
predictions_dir <- file.path(results_dir, "predictions")
points_file <- file.path(results_dir, "evaluation_2018_points.csv")
#
# Number of resamples, seed and the embeddings compared in pairs
#
n_resamples <- 2000
seed <- 2018
embeddings <- c("tessera_unit_y", "ae_centre_y", "btwins", "vicreg", "lejepa")
#
# 1. Read the evaluation summary, with one row per model
#
evaluation <- utils::read.csv(
    system.file("extdata/sbsr2027/accuracy_evaluation_2018.csv", package = "sitsfm")
)
#
# 2. Read the evaluation points and keep those that enter the macro F1
#
points <- utils::read.csv(points_file, colClasses = c(id = "character"))
reference <- sbsr_reference_class(points$class_reference)
kept <- !is.na(reference)
#
# 3. Read the class each model predicted for each point
#
predictions <- sbsr_read_predictions(evaluation, predictions_dir, points$id)
#
# 4. Resample the points within their strata, and the rounds
#
set.seed(seed)
contrasts <- sbsr_bootstrap_contrasts(
    evaluation = evaluation,
    pred = predictions[kept, , drop = FALSE],
    reference = reference[kept],
    stratum = points$stratum[kept],
    n_resamples = n_resamples,
    embeddings = embeddings
)
#
# 5. Save the contrasts and print those whose 95% interval excludes zero
#
sbsr_write_csv(contrasts, file.path(results_dir, "bootstrap_contrasts.csv"))
contrasts[contrasts$both_clear, c("kind", "contrast", "percent", "estimate")]
