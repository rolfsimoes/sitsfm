#
# Experiments of the SBSR 2027 paper: regional embeddings for the
# classification of land use and land cover in the Cerrado in 2018
#
library(sits)
#
# Parameters
#
# 27 Jul 2017, the first commit of sits
seed <- 27072017
n_rounds <- 10
percents <- c(1, 5, 10, 15, 20, 25, 50, 75, 100)
# ts: TempCNN and MLP on 6 Landsat bands; btwins, vicreg, lejepa: regional
# encoders; ae, tessera: AlphaEarth (AEF) and TESSERA vectors
methods <- c(
    "ts_tempcnn6", "ts_mlp6", "btwins", "vicreg", "lejepa",
    "ae_centre_y", "tessera_unit_y"
)
results_dir <- "./data/results/sbsr2027"
samples_repo <- "rolfsimoes/samples-cerrado-sbsr2027"
encoders_repo <- "e-sensing/encoders_cerrado"
#
# Seeds of the rounds: round r uses seeds[r] for its draw and
# for every classifier trained in that round
#
set.seed(seed)
seeds <- sample.int(100000, n_rounds)
#
# Create the directory of the results
#
dir.create(results_dir, recursive = TRUE, showWarnings = FALSE)
#
# Read the labelled samples (Landsat series of 2018, 2020, 2022, 2024)
# and give each its row number as id
#
samples <- sits_from_hf(
    repo = samples_repo,
    file = "train/cerrado-labelled-samples.parquet",
    type = "dataset"
)
samples$id <- seq_len(nrow(samples))
label_year <- as.integer(format(samples$end_date, "%Y"))
#
# Read the evaluation points of 2018; column label is the reference class
#
evaluation <- sits_from_hf(
    repo = samples_repo,
    file = "evaluation/cerrado-evaluation-2018.parquet",
    type = "dataset"
)
#
# Read the AlphaEarth and TESSERA vectors of the same samples and points;
# sample rows follow the series, so the row number is the id
#
ae_samples <- sits_from_hf(
    repo = samples_repo,
    file = "train/cerrado-labelled-samples-alphaearth.parquet",
    type = "dataset"
)
ae_samples$id <- seq_len(nrow(ae_samples))
tessera_samples <- sits_from_hf(
    repo = samples_repo,
    file = "train/cerrado-labelled-samples-tessera.parquet",
    type = "dataset"
)
tessera_samples$id <- seq_len(nrow(tessera_samples))
ae_evaluation <- sits_from_hf(
    repo = samples_repo,
    file = "evaluation/cerrado-evaluation-2018-alphaearth.parquet",
    type = "dataset"
)
tessera_evaluation <- sits_from_hf(
    repo = samples_repo,
    file = "evaluation/cerrado-evaluation-2018-tessera.parquet",
    type = "dataset"
)
#
# Read the regional encoders trained by self-supervised learning
#
btwins_encoder <- sits_from_hf(
    repo = encoders_repo,
    file = "ssl_btwins_tcnn_model_2017_2024.rds",
    type = "model"
)
vicreg_encoder <- sits_from_hf(
    repo = encoders_repo,
    file = "ssl_vicreg_tcnn_model_2017_2024.rds",
    type = "model"
)
lejepa_encoder <- sits_from_hf(
    repo = encoders_repo,
    file = "ssl_lejepa_tcnn_model_2017_2024.rds",
    type = "model"
)
#
# Build the input of each method once, for the samples and the points;
# a training set is later a subset of these rows, selected by id
#
bands <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
samples_6bands <- sits_select(samples, bands = bands)
evaluation_6bands <- sits_select(evaluation, bands = bands)
train_inputs <- list(
    ts_tempcnn6 = samples_6bands,
    ts_mlp6 = samples_6bands,
    btwins = sits_encode(samples, encoder = btwins_encoder),
    vicreg = sits_encode(samples, encoder = vicreg_encoder),
    lejepa = sits_encode(samples, encoder = lejepa_encoder),
    ae_centre_y = ae_samples,
    tessera_unit_y = tessera_samples
)
evaluation_inputs <- list(
    ts_tempcnn6 = evaluation_6bands,
    ts_mlp6 = evaluation_6bands,
    btwins = sits_encode(evaluation, encoder = btwins_encoder),
    vicreg = sits_encode(evaluation, encoder = vicreg_encoder),
    lejepa = sits_encode(evaluation, encoder = lejepa_encoder),
    ae_centre_y = ae_evaluation,
    tessera_unit_y = tessera_evaluation
)
rm(btwins_encoder, vicreg_encoder, lejepa_encoder)
#
# Experiment 2 (without 2018): every sample whose label year is not 2018
#
without_2018 <- samples[label_year != 2018, ]
#
# Shuffle each class of a training set and give each sample its rank,
# its position among the samples of its class after the shuffle
#
rank_in_class <- function(train_set, seed) {
    shuffled <- sits_sample(
        data = train_set,
        frac = 1,
        oversample = FALSE,
        seed = seed
    )
    shuffled$rank <- stats::ave(
        seq_len(nrow(shuffled)), shuffled$label, FUN = seq_along
    )
    shuffled[, c("id", "label", "rank")]
}
#
# Experiment 1 (with 2018): a pool drawn once from all samples, with as
# many samples per class as experiment 2 has in that class
#
n_without_2018 <- table(without_2018$label)
pool_ranked <- rank_in_class(samples, seed = seed)
in_pool <- pool_ranked$rank <= n_without_2018[pool_ranked$label]
pool <- sort(pool_ranked$id[in_pool])
with_2018 <- samples[samples$id %in% pool, ]
utils::write.csv(
    data.frame(id = pool),
    file.path(results_dir, "pool.csv"),
    row.names = FALSE
)
training_sets <- list(with_2018, without_2018) # experiments 1 and 2
#
# Scores: macro F1 is the mean of the F1 of the classes of the reference
#
macro_f1 <- function(reference, predicted) {
    f1 <- sapply(unique(reference), function(k) {
        hits <- sum(reference == k & predicted == k)
        2 * hits / (sum(predicted == k) + sum(reference == k))
    })
    mean(f1)
}
#
# Train and evaluate every round, experiment, fraction and method
#
draws <- list()
predictions <- list()
scores <- list()
for (round in seq_len(n_rounds)) {
    for (experiment in 1:2) {
        #
        # Draw of the round: shuffle each class of the training set
        #
        train_set <- training_sets[[experiment]]
        ranked <- rank_in_class(train_set, seed = seeds[round])
        draws[[length(draws) + 1]] <- data.frame(
            experiment = experiment,
            round = round,
            id = ranked$id,
            rank = ranked$rank
        )
        n_class <- table(ranked$label)
        for (percent in percents) {
            #
            # Keep the first samples of each class: percent of the class,
            # at least 6, or all when the class has fewer
            #
            n_keep <- pmax((n_class * percent) %/% 100, pmin(6, n_class))
            train_ids <- ranked$id[ranked$rank <= n_keep[ranked$label]]
            for (method in methods) {
                #
                # Train the classifier with the seed of the round
                #
                train_input <- train_inputs[[method]]
                train_input <- train_input[train_input$id %in% train_ids, ]
                if (method == "ts_tempcnn6") {
                    ml_method <- sits_tempcnn(
                        batch_size = 128,
                        seed = seeds[round]
                    )
                } else {
                    ml_method <- sits_mlp(seed = seeds[round])
                }
                model <- sits_train(
                    samples = train_input,
                    ml_method = ml_method
                )
                #
                # Classify the evaluation points and score the model
                #
                classified <- sits_classify(
                    data = evaluation_inputs[[method]],
                    ml_model = model
                )
                # the predicted class is the first row of column predicted
                predicted <- sapply(classified$predicted, function(p) {
                    p$class[[1]]
                })
                predictions[[length(predictions) + 1]] <- data.frame(
                    experiment = experiment,
                    round = round,
                    percent = percent,
                    method = method,
                    id = classified$id,
                    predicted = predicted
                )
                scores[[length(scores) + 1]] <- data.frame(
                    experiment = experiment,
                    round = round,
                    seed = seeds[round],
                    percent = percent,
                    method = method,
                    n_train = nrow(train_input),
                    accuracy = mean(predicted == classified$label),
                    macro_f1 = macro_f1(classified$label, predicted)
                )
            }
        }
    }
    #
    # Save all rows so far at the end of each round, so a failure
    # keeps the finished rounds
    #
    utils::write.csv(
        do.call(rbind, draws),
        file.path(results_dir, "draws.csv"),
        row.names = FALSE
    )
    utils::write.csv(
        do.call(rbind, predictions),
        file.path(results_dir, "predictions.csv"),
        row.names = FALSE
    )
    utils::write.csv(
        do.call(rbind, scores),
        file.path(results_dir, "accuracy.csv"),
        row.names = FALSE
    )
}
