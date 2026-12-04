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
    known <- known_seeds()
    expect_identical(nrow(known), 9L)
    set.seed(7L)
    before <- get(".Random.seed", envir = globalenv())
    for (i in seq_len(nrow(known))) {
        got <- sbsr_task_seed(1524L, known$round[[i]], known$percent[[i]])
        expect_identical(got, known_seed(known, known$round[[i]], known$percent[[i]]))
    }
    expect_identical(get(".Random.seed", envir = globalenv()), before)
})

test_that("the task list has the 1,260 tasks and the file names of the paper", {
    tasks <- sbsr_tasks(percents, 10L, methods)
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
    files <- sbsr_model_files("data/models", tasks[rows, ])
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

test_that("each method trains with the hyperparameters and the seed of the paper", {
    seed <- sbsr_task_seed(1524L, 2L, 5L)
    cnn <- environment(sbsr_ml_method("ts_tempcnn6", seed))
    expect_identical(cnn$batch_size, 128)
    expect_identical(cnn$seed, seed)
    expect_identical(cnn$epochs, formals(sits::sits_tempcnn)$epochs)
    for (method in setdiff(methods, "ts_tempcnn6")) {
        mlp <- environment(sbsr_ml_method(method, seed))
        expect_identical(c(mlp$min_delta, mlp$epochs, mlp$batch_size), c(0.005, 150, 128))
        expect_identical(mlp$seed, seed)
        expect_true("optimizer" %in% ls(mlp))
    }
    expect_error(sbsr_ml_method("unknown", seed), "unknown")
})

test_that("the GPU is needed only for models to run", {
    expect_silent(sbsr_require_gpu(0L))
    local_mocked_bindings(.sbsr_cuda_available = function() FALSE)
    expect_error(sbsr_require_gpu(1L), "GPU")
    expect_silent(sbsr_require_gpu(0L))
    expect_true(sbsr_threads() >= 1L)
})

test_that("train_models.R trains each task once, on its draw and with its seed", {
    draw_script <- test_path("..", "..", "analysis", "sbsr2027", "draw_samples.R")
    train_script <- test_path("..", "..", "analysis", "sbsr2027", "train_models.R")
    skip_if_not(
        "seed" %in% names(formals(sits::sits_sample)),
        "sits_sample() has no seed"
    )
    draw_script <- normalizePath(draw_script)
    train_script <- normalizePath(train_script)
    known <- known_seeds()
    withr::local_dir(withr::local_tempdir())
    samples <- stand_in_sits(bands = c(bands6, "NDVI"))
    # the draws of the stand-in, made by the script of the draws
    env <- new.env()
    env$sits_from_hf <- function(...) samples
    source(draw_script, local = env)
    # stand-ins of Hugging Face, the GPU, the encoders and the training;
    # the training records what it was given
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
    env$sbsr_require_gpu <- function(n_models = 1L) invisible(TRUE)
    env$sits_encode <- function(data, encoder, ...) {
        data$time_series <- list(tibble::tibble(Index = as.Date("2018-01-01"), E1 = 1))
        data$source <- encoder
        data
    }
    env$sits_train <- function(samples, ml_method, threads) {
        seen$n <- seen$n + 1L
        list(
            ids = samples$id, bands = setdiff(names(samples$time_series[[1]]), "Index"),
            source = if ("source" %in% names(samples)) samples$source[[1]],
            seed = environment(ml_method)$seed,
            threads = threads
        )
    }
    source(train_script, local = env)
    models_dir <- file.path("data", "results", "sbsr2027", "models")
    draws_dir <- file.path("data", "results", "sbsr2027", "draws")
    tasks <- sbsr_tasks(percents, 10L, methods)
    files <- sbsr_model_files(models_dir, tasks)
    expect_identical(seen$n, 1260L)
    expect_true(all(file.exists(files$rds, files$json)))
    expect_length(list.files(models_dir, pattern = "[.]rds$", recursive = TRUE), 1260L + 9L)
    expect_length(list.files(models_dir, pattern = "[.]tmp$", recursive = TRUE), 0L)
    source_of <- c(
        btwins = "encoder ssl_btwins_tcnn_model_2017_2024.rds",
        ae_centre_y = "alphaearth_labelled_centre_y.parquet",
        tessera_unit_y = "tessera_labelled_unit_y.parquet"
    )
    for (i in which(tasks$round <= 3L & tasks$percent %in% c(1L, 5L, 100L))) {
        task <- tasks[i, ]
        model <- readRDS(files$rds[[i]])
        meta <- jsonlite::read_json(files$json[[i]])
        draw <- utils::read.csv(file.path(
            draws_dir, paste0("experiment-", task$experiment),
            sprintf("round_%02d.csv", task$round)
        ))
        want <- draw$id[draw$percent <= task$percent]
        expect_identical(sort(model$ids), sort(want))
        expect_identical(meta$n_train, length(want))
        expect_identical(model$seed, known_seed(known, task$round, task$percent))
        expect_identical(model$threads, sbsr_threads())
        if (task$method %in% c("ts_mlp6", "ts_tempcnn6")) {
            expect_identical(model$bands, bands6)
        } else if (task$method %in% names(source_of)) {
            expect_identical(model$source, source_of[[task$method]])
        }
        expect_identical(
            c(meta$experiment, meta$round, meta$percent),
            c(task$experiment, task$round, task$percent)
        )
        expect_identical(meta$method, task$method)
        expect_identical(meta$model_md5, unname(tools::md5sum(files$rds[[i]])))
    }
    # a second run trains nothing and changes nothing
    sums <- tools::md5sum(files$rds)
    seen$n <- 0L
    source(train_script, local = env)
    expect_identical(seen$n, 0L)
    expect_identical(tools::md5sum(files$rds), sums)
    # a truncated model and a missing metadata file are trained again alone
    writeBin(readBin(files$rds[[3]], "raw", 10), files$rds[[3]])
    file.remove(files$json[[5]])
    source(train_script, local = env)
    expect_identical(seen$n, 2L)
    # another draw trains again the 63 tasks of that draw
    draw_file <- file.path(draws_dir, "experiment-2", "round_04.csv")
    draw <- utils::read.csv(draw_file)
    utils::write.csv(draw[rev(seq_len(nrow(draw))), ], draw_file, row.names = FALSE)
    seen$n <- 0L
    source(train_script, local = env)
    expect_identical(seen$n, 63L)
})
