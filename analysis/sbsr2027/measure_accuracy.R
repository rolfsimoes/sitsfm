#
# Measure the accuracy and macro F1 of every model
# on the 2018 evaluation points
#
library(sits)
#
# 1. Parameters of the measure
#
results_dir <- "./data/results/sbsr2027"
#
# 2. Read the reference class of the evaluation points
#
evaluation <- sits_from_hf(
    repo = "rolfsimoes/samples-cerrado-sbsr2027",
    file = "evaluation/cerrado-evaluation-2018.parquet",
    type = "dataset"
)
reference <- data.frame(
    id = evaluation$id,
    label = evaluation$label
)
#
# 3. Read the predictions of every model
#
predictions <- list.files(
    path = results_dir,
    pattern = "^predictions_.*\\.csv$",
    full.names = TRUE
) |>
    purrr::map(utils::read.csv) |>
    purrr::list_rbind() |>
    dplyr::left_join(reference, by = "id")
#
# 4. Macro F1: the mean F1 over the classes of the reference
#
macro_f1_score <- function(reference, predicted) {
    purrr::map_dbl(unique(reference), function(k) {
        correct <- sum(reference == k & predicted == k)
        n_predicted <- sum(predicted == k)
        n_reference <- sum(reference == k)
        2 * correct / (n_predicted + n_reference)
    }) |>
        mean()
}
#
# 5. Measure the accuracy and macro F1 of each model
#
accuracy <- predictions |>
    dplyr::group_by(experiment, round, seed, percent, method, n_train) |>
    dplyr::summarise(
        accuracy = mean(predicted == label),
        macro_f1 = macro_f1_score(label, predicted),
        .groups = "drop"
    )
#
# 6. Save the accuracy of every model
#
utils::write.csv(
    accuracy,
    file.path(results_dir, "accuracy.csv"),
    row.names = FALSE
)
