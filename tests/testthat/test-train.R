# The functions and the run of train_models.R. The training is replaced by a
# stand-in that records what it was given, so no model is trained here.
percents <- c(1L, 5L, 10L, 15L, 20L, 25L, 50L, 75L, 100L)
methods <- c(
    "btwins", "vicreg", "lejepa", "ts_mlp6", "ts_tempcnn6", "ae_centre_y", "tessera_unit_y"
)
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
# known values, made by streams.R of the code of the paper in another process
known_seeds <- function() {
    utils::read.csv(test_path("fixtures", "task_seeds.csv"))
}
known_seed <- function(known, round, percent) {
    row <- known[known$round == round & known$percent == percent, ]
    as.integer(unlist(row[paste0("s", 1:7)]))
}

test_that("the seed of a task is the stream of the code of the paper", {
    fns <- script_functions("train_models.R")
    known <- known_seeds()
    expect_identical(nrow(known), 9L)
    set.seed(7L)
    before <- get(".Random.seed", envir = globalenv())
    for (i in seq_len(nrow(known))) {
        got <- fns$task_seed(1524L, known$round[[i]], known$percent[[i]])
        expect_identical(got, known_seed(known, known$round[[i]], known$percent[[i]]))
    }
    expect_identical(get(".Random.seed", envir = globalenv()), before)
})

test_that("the task list has the 1,260 tasks and the file names of the paper", {
    fns <- script_functions("train_models.R")
    tasks <- fns$list_tasks(percents, 10L, methods)
    expect_identical(names(tasks), c("experiment", "round", "percent", "method"))
    expect_identical(nrow(tasks), 1260L)
    expect_false(anyDuplicated(tasks) > 0)
    # every 1% task first, then 5%; within a fraction round by round
    expect_true(all(tasks$percent[1:140] == 1L))
    expect_identical(tasks$method[1:7], methods)
    expect_identical(tasks$experiment[1:14], rep(1:2, each = 7))
    expect_identical(tasks$round[15], 2L)
    # names built by model_files() of train_tasks.R of the paper
    pick <- function(e, r, p, m) {
        which(tasks$experiment == e & tasks$round == r & tasks$percent == p & tasks$method == m)
    }
    rows <- c(
        pick(1, 1, 1, "btwins"), pick(2, 10, 100, "tessera_unit_y"),
        pick(1, 3, 15, "ts_tempcnn6")
    )
    expect_identical(rows[1:2], c(1L, 1260L))
    files <- fns$model_files("data/models", tasks[rows, ])
    expect_identical(files$rds, c(
        "data/models/experiment-1/round-01/experiment_1_round_01_btwins_p001.rds",
        "data/models/experiment-2/round-10/experiment_2_round_10_tessera_unit_y_p100.rds",
        "data/models/experiment-1/round-03/experiment_1_round_03_ts_tempcnn6_p015.rds"
    ))
    expect_identical(files$json, c(
        "data/models/experiment-1/round-01/experiment_1_round_01_btwins_p001.json",
        "data/models/experiment-2/round-10/experiment_2_round_10_tessera_unit_y_p100.json",
        "data/models/experiment-1/round-03/experiment_1_round_03_ts_tempcnn6_p015.json"
    ))
})

test_that("each method trains with the settings and the seed of the paper", {
    fns <- script_functions("train_models.R")
    seed <- fns$task_seed(1524L, 2L, 5L)
    cnn <- environment(fns$ml_method("ts_tempcnn6", seed))
    # TempCNN of the paper: batches of 128, the other settings of sits
    expect_identical(cnn$batch_size, 128)
    expect_identical(cnn$seed, seed)
    expect_identical(cnn$epochs, formals(sits::sits_tempcnn)$epochs)
    for (method in setdiff(methods, "ts_tempcnn6")) {
        mlp <- environment(fns$ml_method(method, seed))
        # the settings of the paper, which are the defaults of sits_mlp()
        expect_identical(c(mlp$min_delta, mlp$epochs, mlp$batch_size), c(0.005, 150, 128))
        expect_identical(mlp$seed, seed)
    }
    expect_error(fns$ml_method("unknown", seed), "unknown")
})

test_that("an input must have the samples in their order", {
    fns <- script_functions("train_models.R")
    samples <- data.frame(label = c("a", "b"), longitude = 1:2, latitude = 3:4, id = 7:8)
    x <- samples[c("label", "longitude", "latitude")]
    expect_identical(fns$same_samples(x, samples)$id, 7:8)
    expect_error(fns$same_samples(x[2:1, ], samples), "order")
    expect_error(fns$same_samples(x[1, ], samples), "order")
})

test_that("a model is saved whole, its metadata after it", {
    fns <- script_functions("train_models.R")
    dir <- withr::local_tempdir()
    files <- fns$model_files(dir, list(experiment = 1L, round = 2L, percent = 5L, method = "btwins"))
    fns$save_model(list(weights = 1:3), files, list(experiment = 1L, n_train = 66L))
    expect_identical(readRDS(files$rds), list(weights = 1:3))
    meta <- jsonlite::read_json(files$json)
    expect_identical(meta$n_train, 66L)
    expect_identical(meta$model_md5, unname(tools::md5sum(files$rds)))
    expect_length(list.files(dir, pattern = "[.]tmp$", recursive = TRUE), 0L)
    # the evaluation reads a model as whole when its metadata are not older
    expect_true(file.mtime(files$json) >= file.mtime(files$rds))
})

test_that("train_models.R trains each task once, on its draw and with its seed", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    # read before the change of folder, since test_path() is relative
    draw_fns <- script_functions("draw_samples.R")
    fns <- script_functions("train_models.R")
    known <- known_seeds()
    # the test samples as Hugging Face gives them: the script numbers the
    # rows itself, and the draws refer to those numbers
    samples <- readRDS(system.file("extdata", "sbsr2027", "test_samples.rds", package = "sitsfm"))
    samples$id <- NULL
    numbered <- samples
    numbered$id <- seq_len(nrow(samples))
    withr::local_dir(withr::local_tempdir())
    draws_dir <- file.path("data", "results", "sbsr2027", "draws")
    draws <- draw_fns$draw_experiments(numbered, seed = 1524L, n_rounds = 10L)
    for (e in 1:2) {
        for (r in 1:10) {
            x <- draws$rounds[draws$rounds$experiment == e & draws$rounds$round == r, ]
            draw_fns$write_csv(x[c("id", "percent")], file.path(
                draws_dir, paste0("experiment-", e), sprintf("round_%02d.csv", r)
            ))
        }
    }
    # stand-ins of Hugging Face, the encoders and the training; the training
    # records what it was given. No stand-in of the GPU: the script must run
    # without one.
    seen <- new.env()
    seen$n <- 0L
    env <- new.env()
    env$sits_from_hf <- function(repo, file, type) {
        if (type == "model") {
            return(paste("encoder", file))
        }
        if (repo == "e-sensing/samples_cerrado") {
            return(samples)
        }
        x <- samples
        x$time_series <- list(tibble::tibble(Index = as.Date("2018-01-01"), E1 = 1))
        x$source <- file
        x
    }
    env$sits_encode <- function(data, encoder, ...) {
        data$time_series <- list(tibble::tibble(Index = as.Date("2018-01-01"), E1 = 1))
        data$source <- encoder
        data
    }
    env$sits_train <- function(samples, ml_method, ...) {
        seen$n <- seen$n + 1L
        list(
            ids = samples$id, bands = setdiff(names(samples$time_series[[1]]), "Index"),
            source = if ("source" %in% names(samples)) samples$source[[1]],
            seed = environment(ml_method)$seed
        )
    }
    source(train_script, local = env)
    models_dir <- file.path("data", "results", "sbsr2027", "models")
    tasks <- fns$list_tasks(percents, 10L, methods)
    files <- fns$model_files(models_dir, tasks)
    expect_identical(seen$n, 1260L)
    expect_true(all(file.exists(files$rds, files$json)))
    # no saved inputs and no partial files
    expect_length(list.files(models_dir, pattern = "[.]rds$", recursive = TRUE), 1260L)
    expect_length(list.files(models_dir, pattern = "[.]tmp$", recursive = TRUE), 0L)
    source_of <- c(
        btwins = "encoder ssl_btwins_tcnn_model_2017_2024.rds",
        vicreg = "encoder ssl_vicreg_tcnn_model_2017_2024.rds",
        lejepa = "encoder ssl_lejepa_tcnn_model_2017_2024.rds",
        ae_centre_y = "alphaearth_labelled_centre_y.parquet",
        tessera_unit_y = "tessera_labelled_unit_y.parquet"
    )
    for (i in which(tasks$round <= 3L & tasks$percent %in% c(1L, 5L, 100L))) {
        task <- tasks[i, ]
        model <- readRDS(files$rds[[i]])
        meta <- jsonlite::read_json(files$json[[i]])
        draw_file <- file.path(
            draws_dir, paste0("experiment-", task$experiment),
            sprintf("round_%02d.csv", task$round)
        )
        draw <- utils::read.csv(draw_file)
        want <- draw$id[draw$percent <= task$percent]
        expect_identical(sort(model$ids), sort(want))
        expect_identical(meta$n_train, length(want))
        expect_identical(model$seed, known_seed(known, task$round, task$percent))
        if (task$method %in% c("ts_mlp6", "ts_tempcnn6")) {
            expect_identical(sort(model$bands), sort(bands6))
        } else {
            expect_identical(model$source, source_of[[task$method]])
        }
        expect_identical(
            c(meta$experiment, meta$round, meta$percent),
            c(task$experiment, task$round, task$percent)
        )
        expect_identical(meta$method, task$method)
        expect_identical(meta$draw_md5, unname(tools::md5sum(draw_file)))
        expect_identical(meta$model_md5, unname(tools::md5sum(files$rds[[i]])))
    }
})
