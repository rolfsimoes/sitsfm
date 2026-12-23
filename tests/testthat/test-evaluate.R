# The functions and the run of evaluate_models.R, which predicts the
# evaluation points of 2018 with every saved model. The classifier is a
# stand-in that returns the classes a model holds, so no model runs here.
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
# 10 evaluation points as sits_from_hf() gives them: id from `csv:id`, the
# reference class in label and the stratum of the sample design
eval_series <- function() {
    x <- tibble::tibble(
        longitude = -47 - (1:10) / 7, latitude = -14 - (1:10) / 9,
        start_date = as.Date("2017-01-01"), end_date = as.Date("2018-12-01"),
        label = c(rep("Cerrado", 4), "Cerradao", "Cerradao", "Pasture", "Pasture",
                  "Open_Cerrado", "Annual_Crop"),
        cube = "LANDSAT", id = c(101L, 102L, 103L, 104L, 205L, 206L, 307L, 308L, 309L, 410L),
        stratum = rep(c("tc11", "tc1_v14a3"), each = 5L),
        time_series = lapply(1:10, function(i) {
            ts <- tibble::tibble(Index = as.Date(c("2017-01-01", "2018-12-01")))
            for (band in c(bands6, "NDVI")) ts[[band]] <- c(i, i + 0.5) / 100
            ts
        })
    )
    class(x) <- c("sits", class(x))
    x
}
# the embeddings of the points: one date, the dimensions as bands
eval_vectors <- function(series, bands, cube) {
    x <- series
    x$cube <- cube
    x$time_series <- lapply(seq_len(nrow(x)), function(i) {
        ts <- tibble::tibble(Index = as.Date("2018-01-01"))
        for (b in bands) ts[[b]] <- i / 10
        ts
    })
    x
}
# a saved model as train_models.R leaves it: the rds, then its metadata with
# the seeds of the paper; a model of an encoder names the md5 of its encoder
save_stand_in_model <- function(models_dir, task, pred, encoder_md5 = NULL) {
    name <- sprintf(
        "%s/experiment-%d/round-%02d/experiment_%d_round_%02d_%s_p%03d",
        models_dir, task$experiment, task$round, task$experiment, task$round,
        task$method, task$percent
    )
    dir.create(dirname(name), recursive = TRUE, showWarnings = FALSE)
    rds <- paste0(name, ".rds")
    saveRDS(list(pred = pred), rds)
    meta <- c(
        as.list(task), seed = 27072017L, round_seed = paper_round_seeds[[task$round]],
        model_md5 = unname(tools::md5sum(rds))
    )
    meta$encoder_md5 <- encoder_md5
    jsonlite::write_json(meta, paste0(name, ".json"), auto_unbox = TRUE, digits = NA)
    rds
}
encoders_dir <- file.path("data", "results", "sbsr2027", "encoders")
# the encoder of Barlow Twins in the folder, pinned in the copy of dataset.R;
# the stand-in is the text the stand-in of sits_encode() passes on; gives its md5
write_btwins_encoder <- function(content = "encoder ssl_btwins_tcnn_model_2017_2024.rds") {
    dir.create(encoders_dir, recursive = TRUE, showWarnings = FALSE)
    file <- file.path(encoders_dir, "ssl_btwins_tcnn_model_2017_2024.rds")
    saveRDS(content, file)
    pin_encoders(file)
    unname(tools::md5sum(file))
}

test_that("an input must have the evaluation points in their order", {
    fns <- script_functions("evaluate_models.R")
    series <- eval_series()
    x <- eval_vectors(series, sprintf("A%02d", 0:63), "ALPHAEARTH")
    expect_identical(fns$same_points(x, series), x)
    expect_error(fns$same_points(x[10:1, ], series), "order")
    expect_error(fns$same_points(x[1:9, ], series), "order")
})

test_that("the saved models are listed from their metadata", {
    fns <- script_functions("evaluate_models.R")
    dir <- withr::local_tempdir()
    tasks <- data.frame(
        experiment = c(2L, 1L, 1L), round = c(1L, 3L, 1L), percent = c(5L, 1L, 100L),
        method = c("btwins", "ts_mlp6", "tessera_unit_y")
    )
    md5 <- list("abcd", NULL, NULL)
    rds <- vapply(1:3, function(i) save_stand_in_model(dir, tasks[i, ], "Cerrado", md5[[i]]), "")
    # a file left by a stopped save is not a model
    writeLines("{}", file.path(dir, "experiment-1", "round-01", "x.json.tmp"))
    got <- fns$list_models(dir)
    expect_identical(
        names(got),
        c("experiment", "round", "percent", "method", "model_md5", "encoder_md5", "rds")
    )
    # only a model of an encoder names an encoder
    expect_identical(got$encoder_md5, c(NA, NA, "abcd"))
    # in the order of experiment, round, fraction and method
    expect_identical(got$method, c("tessera_unit_y", "ts_mlp6", "btwins"))
    expect_identical(got$experiment, c(1L, 1L, 2L))
    expect_identical(got$rds, rds[c(3L, 2L, 1L)])
    expect_identical(got$model_md5, unname(tools::md5sum(rds[c(3L, 2L, 1L)])))
})

test_that("a prediction is current when it names the md5 of its model", {
    fns <- script_functions("evaluate_models.R")
    dir <- withr::local_tempdir()
    series <- eval_series()
    model <- data.frame(
        experiment = 1L, round = 2L, percent = 5L, method = "btwins",
        model_md5 = "0123", rds = "models/m.rds"
    )
    file <- fns$prediction_file(dir, model)
    expect_identical(file, file.path(
        dir, "experiment-1", "round-02", "experiment_1_round_02_btwins_p005_pred.parquet"
    ))
    expect_false(fns$is_current(file, "0123"))
    classified <- tibble::tibble(
        predicted = lapply(series$label, function(x) tibble::tibble(class = x))
    )
    fns$write_predictions(classified, series, model, file)
    p <- as.data.frame(arrow::read_parquet(file))
    expect_identical(names(p), c(
        "experiment", "round", "percent", "method", "model", "model_md5", "id", "predicted"
    ))
    expect_identical(p$id, series$id)
    expect_identical(as.character(p$predicted), series$label)
    expect_true(all(p$model == "models/m.rds" & p$model_md5 == "0123"))
    expect_true(fns$is_current(file, "0123"))
    expect_false(fns$is_current(file, "4567"))
    # written whole, with no temporary file left
    expect_identical(list.files(dirname(file)), basename(file))
    expect_error(fns$write_predictions(classified[1:9, ], series, model, file), "one class")
})

test_that("evaluate_models.R predicts each saved model once, and again when it changes", {
    script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "evaluate_models.R"))
    fns <- script_functions("evaluate_models.R")
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    # the folders of the script
    models_dir <- "./data/results/sbsr2027/models"
    predictions_dir <- "./data/results/sbsr2027/predictions"
    series <- eval_series()
    ae <- eval_vectors(series, sprintf("A%02d", 0:63), "ALPHAEARTH")
    tessera <- eval_vectors(series, sprintf("T%03d", 0:127), "TESSERA")
    # three saved models, each a known prediction
    pred_a <- c("Cerrado", "Cerrado", "Cerradao", "Open_Cerrado", "Cerradao",
                "Cerradao", "Pasture", "Cerrado", "Open_Cerrado", "Pasture")
    pred_b <- series$label
    models <- data.frame(
        experiment = c(1L, 2L, 1L), round = c(1L, 1L, 2L), percent = c(1L, 1L, 5L),
        method = c("btwins", "ts_tempcnn6", "tessera_unit_y")
    )
    preds <- list(pred_a, pred_b, pred_a)
    encoder_md5 <- list(write_btwins_encoder(), NULL, NULL)
    rds <- vapply(1:3, function(i) {
        save_stand_in_model(models_dir, models[i, ], preds[[i]], encoder_md5[[i]])
    }, "")
    # stand-ins of Hugging Face, the encoder and the classifier, which record
    # what they were given; no stand-in of the GPU
    seen <- new.env()
    env <- new.env()
    env$download.file <- function(...) stop("these folders hold everything: no download")
    env$sits_from_hf <- function(repo, file, type) {
        if (type == "model") {
            stop("the encoders come from the folder or from download.file()")
        }
        if (repo != dataset_names$dataset_repo) stop("unknown repository ", repo)
        switch(file,
            "evaluation/cerrado-evaluation-2018.parquet" = series,
            "evaluation/cerrado-evaluation-2018-alphaearth.parquet" = ae,
            "evaluation/cerrado-evaluation-2018-tessera.parquet" = tessera,
            stop("unknown file ", file)
        )
    }
    env$sits_encode <- function(data, encoder, ...) {
        data$cube <- encoder
        data
    }
    env$sits_classify <- function(data, ml_model, ...) {
        seen$inputs <- c(seen$inputs, list(data))
        tibble::tibble(
            predicted = lapply(ml_model$pred, function(x) tibble::tibble(class = x))
        )
    }
    source(script, local = env)
    files <- fns$prediction_file(predictions_dir, models)
    expect_length(list.files(predictions_dir, recursive = TRUE), 3L)
    for (i in 1:3) {
        p <- as.data.frame(arrow::read_parquet(files[[i]]))
        expect_identical(p$id, series$id)
        expect_identical(as.character(p$predicted), preds[[i]])
        expect_true(all(p$model == rds[[i]]))
        expect_true(all(p$model_md5 == unname(tools::md5sum(rds[[i]]))))
        expect_true(all(p$method == models$method[[i]] & p$percent == models$percent[[i]]))
    }
    # the encoder comes from the folder; each method gets its own input
    expect_length(seen$inputs, 3L)
    cubes <- vapply(seen$inputs, function(x) x$cube[[1]], "")
    expect_setequal(cubes, c("encoder ssl_btwins_tcnn_model_2017_2024.rds", "LANDSAT", "TESSERA"))
    series_input <- seen$inputs[[which(cubes == "LANDSAT")]]
    expect_identical(setdiff(names(series_input$time_series[[1]]), "Index"), bands6)
    # a second run predicts nothing
    before <- unname(tools::md5sum(files))
    seen$inputs <- NULL
    source(script, local = env)
    expect_null(seen$inputs)
    expect_identical(unname(tools::md5sum(files)), before)
    # a model trained again is predicted again, and only it
    save_stand_in_model(models_dir, models[2, ], rev(pred_b))
    source(script, local = env)
    expect_length(seen$inputs, 1L)
    p <- as.data.frame(arrow::read_parquet(files[[2]]))
    expect_identical(as.character(p$predicted), rev(pred_b))
    expect_identical(unname(tools::md5sum(files[-2])), before[-2])
    # embeddings in another order than the series stop the run
    ae <- ae[10:1, ]
    expect_error(source(script, local = env), "order")
})

test_that("a model trained on another encoder than the saved one stops the run", {
    script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "evaluate_models.R"))
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    models_dir <- "./data/results/sbsr2027/models"
    series <- eval_series()
    ae <- eval_vectors(series, sprintf("A%02d", 0:63), "ALPHAEARTH")
    tessera <- eval_vectors(series, sprintf("T%03d", 0:127), "TESSERA")
    # another encoder was pinned after the model was trained
    old_md5 <- write_btwins_encoder("encoder before")
    write_btwins_encoder("encoder after")
    task <- data.frame(experiment = 1L, round = 1L, percent = 1L, method = "btwins")
    save_stand_in_model(models_dir, task, series$label, old_md5)
    seen <- new.env()
    env <- new.env()
    env$download.file <- function(...) stop("these folders hold everything: no download")
    env$sits_from_hf <- function(repo, file, type) {
        switch(file,
            "evaluation/cerrado-evaluation-2018.parquet" = series,
            "evaluation/cerrado-evaluation-2018-alphaearth.parquet" = ae,
            "evaluation/cerrado-evaluation-2018-tessera.parquet" = tessera,
            stop("unknown file ", file)
        )
    }
    env$sits_encode <- function(data, encoder, ...) data
    env$sits_classify <- function(data, ml_model, ...) {
        seen$n <- 1L
        tibble::tibble(predicted = lapply(ml_model$pred, function(x) tibble::tibble(class = x)))
    }
    expect_error(source(script, local = env), "another encoder")
    expect_null(seen$n)
})

# The model repository of 3 models as the builder lays it out, and the pinned
# encoder, in `hub` of the current folder; the local results folder is then
# removed, as for a reader. Gives what the tests compare with.
build_hub <- function() {
    models_dir <- "./data/results/sbsr2027/models"
    series <- eval_series()
    tasks <- data.frame(
        experiment = c(1L, 2L, 1L), round = c(1L, 1L, 2L), percent = c(1L, 1L, 5L),
        method = c("btwins", "ts_tempcnn6", "tessera_unit_y")
    )
    encoder_md5 <- list(write_btwins_encoder(), NULL, NULL)
    rds <- vapply(1:3, function(i) {
        save_stand_in_model(models_dir, tasks[i, ], series$label, encoder_md5[[i]])
    }, "")
    # the encoder goes to the pinned repository, the models to the model one
    encoder_file <- file.path(encoders_dir, "ssl_btwins_tcnn_model_2017_2024.rds")
    hub <- file.path(getwd(), "hub")
    hub_put_encoder(hub, encoder_file)
    local <- list.files(models_dir, recursive = TRUE, full.names = TRUE)
    paths <- sub("^[.]/data/results/sbsr2027/", "", local)
    for (i in seq_along(local)) hub_put(hub, local[[i]], paths[[i]])
    dir.create(file.path(hub, "descriptor"))
    utils::write.csv(
        data.frame(file = paths), file.path(hub, "descriptor", "files.csv"), row.names = FALSE
    )
    unlink("data/results/sbsr2027", recursive = TRUE)
    list(
        hub = hub, series = series, tasks = tasks, rds = rds, paths = paths,
        json = grep("^models/.*[.]json$", paths, value = TRUE),
        encoder_file = encoder_file, encoder_md5 = encoder_md5[[1]]
    )
}
# The environment that runs evaluate_models.R on the stand-ins of Hugging Face
# and the classifier, with the stand-in model repository
hub_env <- function(fixture, seen) {
    series <- fixture$series
    ae <- eval_vectors(series, sprintf("A%02d", 0:63), "ALPHAEARTH")
    tessera <- eval_vectors(series, sprintf("T%03d", 0:127), "TESSERA")
    env <- new.env()
    env$download.file <- hub_download_file(fixture$hub, seen)
    env$sits_from_hf <- function(repo, file, type) {
        if (repo != dataset_names$dataset_repo) stop("unknown repository ", repo)
        switch(file,
            "evaluation/cerrado-evaluation-2018.parquet" = series,
            "evaluation/cerrado-evaluation-2018-alphaearth.parquet" = ae,
            "evaluation/cerrado-evaluation-2018-tessera.parquet" = tessera,
            stop("unknown file ", file)
        )
    }
    env$sits_encode <- function(data, encoder, ...) data
    env$sits_classify <- function(data, ml_model, ...) {
        tibble::tibble(predicted = lapply(ml_model$pred, function(x) tibble::tibble(class = x)))
    }
    env
}
evaluate_script <- function() {
    normalizePath(test_path("..", "..", "analysis", "sbsr2027", "evaluate_models.R"))
}

test_that("evaluate_models.R downloads the encoder and the models that the folder lacks", {
    script <- evaluate_script()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    fx <- build_hub()
    seen <- new.env()
    env <- hub_env(fx, seen)
    source(script, local = env)
    # the descriptor, the 3 metadata and the 3 models, and the pinned encoder
    expect_setequal(seen$downloads, c("descriptor/files.csv", fx$paths, basename(fx$encoder_file)))
    expect_length(seen$downloads, 1L + 6L + 1L)
    expect_length(list.files("data/results/sbsr2027/predictions", recursive = TRUE), 3L)
    for (i in 1:3) {
        meta <- jsonlite::read_json(sub("[.]rds$", ".json", fx$rds[[i]]))
        expect_identical(unname(tools::md5sum(fx$rds[[i]])), meta$model_md5)
    }
    expect_identical(unname(tools::md5sum(fx$encoder_file)), fx$encoder_md5)
    # the descriptor is kept, and the folder of the downloads is gone
    expect_true(file.exists("data/results/sbsr2027/models/files.csv"))
    expect_false(dir.exists("data/results/sbsr2027/models.download"))
    # a second run has every prediction current and downloads nothing
    seen$downloads <- NULL
    source(script, local = env)
    expect_null(seen$downloads)
})

test_that("a download that fails in the middle of the metadata leaves no part of them in the folder", {
    script <- evaluate_script()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    fx <- build_hub()
    seen <- new.env()
    env <- hub_env(fx, seen)
    # the 2nd of the 3 metadata files fails; the message names the HTTP status
    seen$fail <- fx$json[[2]]
    expect_message(
        expect_error(source(script, local = env), "not downloaded"),
        "429 Too Many Requests"
    )
    models_dir <- "data/results/sbsr2027/models"
    expect_length(list.files(models_dir, recursive = TRUE), 0L)
    expect_false(dir.exists("data/results/sbsr2027/predictions"))
    # the files that arrived wait outside the folder, so the next run asks only
    # for the one that failed
    seen$fail <- NULL
    seen$downloads <- NULL
    source(script, local = env)
    expect_true(fx$json[[2]] %in% seen$downloads)
    expect_false(any(fx$json[c(1, 3)] %in% seen$downloads))
    expect_length(list.files(models_dir, pattern = "[.]json$", recursive = TRUE), 3L)
    expect_length(list.files("data/results/sbsr2027/predictions", recursive = TRUE), 3L)
    expect_false(dir.exists("data/results/sbsr2027/models.download"))
})

test_that("a folder from the model repository with a metadata file missing is completed or refused", {
    script <- evaluate_script()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    fx <- build_hub()
    seen <- new.env()
    env <- hub_env(fx, seen)
    source(script, local = env)
    # one metadata file removed
    gone <- file.path("data/results/sbsr2027", fx$json[[3]])
    unlink(gone)
    seen$downloads <- NULL
    seen$fail <- fx$json[[3]]
    expect_error(suppressMessages(source(script, local = env)), "not downloaded")
    expect_false(file.exists(gone))
    seen$fail <- NULL
    seen$downloads <- NULL
    source(script, local = env)
    expect_identical(seen$downloads, fx$json[[3]])
    expect_true(file.exists(gone))
    # a folder the user trained has no descriptor of ours, and is evaluated as it is
    unlink("data/results/sbsr2027/models/files.csv")
    unlink(gone)
    seen$downloads <- NULL
    source(script, local = env)
    expect_null(seen$downloads)
})

# Runs evaluate_models.R on the stand-ins, with no download; the classifier
# counts its calls in seen$n
local_env <- function(series, seen) {
    ae <- eval_vectors(series, sprintf("A%02d", 0:63), "ALPHAEARTH")
    tessera <- eval_vectors(series, sprintf("T%03d", 0:127), "TESSERA")
    env <- new.env()
    env$download.file <- function(...) stop("these folders hold everything: no download")
    env$sits_from_hf <- function(repo, file, type) {
        switch(file,
            "evaluation/cerrado-evaluation-2018.parquet" = series,
            "evaluation/cerrado-evaluation-2018-alphaearth.parquet" = ae,
            "evaluation/cerrado-evaluation-2018-tessera.parquet" = tessera,
            stop("unknown file ", file)
        )
    }
    env$sits_encode <- function(data, encoder, ...) data
    env$sits_classify <- function(data, ml_model, ...) {
        seen$n <- c(seen$n, 1L)
        tibble::tibble(predicted = lapply(ml_model$pred, function(x) tibble::tibble(class = x)))
    }
    env
}

test_that("a model predicted before with another encoder than the pinned one stops the run", {
    script <- evaluate_script()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    models_dir <- "./data/results/sbsr2027/models"
    series <- eval_series()
    task <- data.frame(experiment = 1L, round = 1L, percent = 1L, method = "btwins")
    save_stand_in_model(models_dir, task, series$label, write_btwins_encoder())
    seen <- new.env()
    env <- local_env(series, seen)
    source(script, local = env)
    expect_length(seen$n, 1L)
    # another encoder pinned: the prediction is current, the model is not
    write_btwins_encoder("encoder pinned later")
    seen$n <- NULL
    expect_error(source(script, local = env), "another encoder")
    expect_null(seen$n)
})

test_that("a model of another round seed, or with none, stops the run before any prediction", {
    script <- evaluate_script()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    models_dir <- "./data/results/sbsr2027/models"
    series <- eval_series()
    tasks <- data.frame(
        experiment = c(1L, 2L, 1L), round = c(1L, 1L, 2L), percent = c(1L, 1L, 5L),
        method = c("ts_mlp6", "ts_tempcnn6", "tessera_unit_y")
    )
    rds <- vapply(1:3, function(i) save_stand_in_model(models_dir, tasks[i, ], series$label), "")
    json <- sub("[.]rds$", ".json", rds)
    seen <- new.env()
    env <- local_env(series, seen)
    # a model of the old seed scheme: no round seed in its metadata
    meta <- jsonlite::read_json(json[[3]])
    meta$round_seed <- NULL
    jsonlite::write_json(meta, json[[3]], auto_unbox = TRUE, digits = NA)
    expect_error(source(script, local = env), json[[3]], fixed = TRUE)
    expect_null(seen$n)
    expect_false(dir.exists("data/results/sbsr2027/predictions"))
    # a model of the round seed of another round
    meta$round_seed <- paper_round_seeds[[1L]]
    jsonlite::write_json(meta, json[[3]], auto_unbox = TRUE, digits = NA)
    expect_error(source(script, local = env), json[[3]], fixed = TRUE)
    expect_null(seen$n)
    # the seeds of the paper: every model is predicted
    meta$round_seed <- paper_round_seeds[[2L]]
    jsonlite::write_json(meta, json[[3]], auto_unbox = TRUE, digits = NA)
    source(script, local = env)
    expect_length(seen$n, 3L)
})

test_that("with a draws folder, a model of another draw stops the run before any prediction", {
    script <- evaluate_script()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    models_dir <- "./data/results/sbsr2027/models"
    series <- eval_series()
    # the draw files of the two models, beside the models folder
    draw_of <- function(e, r) {
        file.path(
            "data", "results", "sbsr2027", "draws", paste0("experiment-", e),
            sprintf("round_%02d.csv", r)
        )
    }
    tasks <- data.frame(
        experiment = c(1L, 2L), round = c(1L, 2L), percent = 1L, method = "ts_mlp6"
    )
    json <- character()
    for (i in 1:2) {
        draw <- draw_of(tasks$experiment[[i]], tasks$round[[i]])
        dir.create(dirname(draw), recursive = TRUE, showWarnings = FALSE)
        utils::write.csv(
            data.frame(
                id = series$id, percent = 1L, round_seed = paper_round_seeds[[tasks$round[[i]]]]
            ),
            draw, row.names = FALSE
        )
        rds <- save_stand_in_model(models_dir, tasks[i, ], series$label)
        json[[i]] <- sub("[.]rds$", ".json", rds)
        meta <- jsonlite::read_json(json[[i]])
        meta$draw_md5 <- unname(tools::md5sum(draw))
        jsonlite::write_json(meta, json[[i]], auto_unbox = TRUE, digits = NA)
    }
    seen <- new.env()
    env <- local_env(series, seen)
    # the second model was trained on a draw of the old scheme
    meta <- jsonlite::read_json(json[[2]])
    meta$draw_md5 <- "0123456789abcdef0123456789abcdef"
    jsonlite::write_json(meta, json[[2]], auto_unbox = TRUE, digits = NA)
    expect_error(source(script, local = env), json[[2]], fixed = TRUE)
    expect_null(seen$n)
    expect_false(dir.exists("data/results/sbsr2027/predictions"))
    # the draw of the second model is not in the folder
    meta$draw_md5 <- unname(tools::md5sum(draw_of(2L, 2L)))
    jsonlite::write_json(meta, json[[2]], auto_unbox = TRUE, digits = NA)
    file.rename(draw_of(2L, 2L), "moved.csv")
    expect_error(source(script, local = env), json[[2]], fixed = TRUE)
    expect_null(seen$n)
    # the current draws: both models are predicted
    file.rename("moved.csv", draw_of(2L, 2L))
    source(script, local = env)
    expect_length(seen$n, 2L)
})
