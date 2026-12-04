test_that("a point is right by the class mapping of the paper, by hand", {
    # 8 right, 3 wrong, 2 left out; VS takes any natural class
    reference <- c(
        "Pastagem", "VS", "VS", "VS", "VS", "A_Temp1ciclo", "A_TempMciclo",
        "A_Perene", "A_SemiPerene", "Silvicultura", "Urbanizada", "0", "Pastagem"
    )
    predicted <- c(
        "Pasture", "Cerradao", "Cerrado", "Open_Cerrado", "Pasture",
        "Annual_Crop", "Annual_Crop", "Sugarcane", "Sugarcane", "Silviculture",
        "Pasture", "Pasture", "Water"
    )
    hand <- c(
        TRUE, TRUE, TRUE, TRUE, FALSE, TRUE, TRUE, FALSE, TRUE, TRUE, NA, NA, FALSE
    )
    expect_identical(sbsr_point_correct(predicted, reference), hand)
    expect_identical(sbsr_point_correct(factor(predicted), factor(reference)), hand)
    # TerraClass counts mangroves and natural non-vegetated areas as natural
    expect_identical(
        sbsr_point_correct(c("Mangrove", "Nat_NonVeg", "Water"), rep("VS", 3)),
        c(TRUE, TRUE, FALSE)
    )
    # a class of V14A as reference is right only for itself
    expect_identical(
        sbsr_point_correct(c("Cerrado", "Cerradao"), c("Cerradao", "Cerradao")),
        c(FALSE, TRUE)
    )
    expect_error(sbsr_point_correct("Pasture", "Agua"), "outside the mapping")
    expect_error(sbsr_point_correct(c("Pasture", NA), rep("Pastagem", 2)))
})

test_that("the stratified accuracy weights each stratum by its area, by hand", {
    # strata A (area 75) 1 of 2 right, B (25) 2 of 2; C has only a left-out
    # point and D no point, so both drop out: 0.75 * 0.5 + 0.25 * 1 = 0.625
    area <- c(A = 75, B = 25, C = 100, D = 50)
    got <- sbsr_stratified_accuracy(
        c(TRUE, FALSE, TRUE, TRUE, NA), c("A", "A", "B", "B", "C"), area
    )
    expect_equal(got, 0.625)
    expect_error(
        sbsr_stratified_accuracy(c(TRUE, FALSE), c("A", "E"), area),
        "without area"
    )
})

test_that("the weighted F1 weights each class by its reference points, by hand", {
    # reference A A A A B B B C C C, predicted A A B Water B B A C A C:
    # A 2 right of 4 predicted and 4 true, F1 0.5; B 2 of 3 and 3, F1 2/3;
    # C 2 of 2 and 3, F1 0.8; Water has no F1 of its own
    reference <- rep(c("A", "B", "C"), c(4, 3, 3))
    pred <- cbind(c("A", "A", "B", "Water", "B", "B", "A", "C", "A", "C"))
    # (4 * 0.5 + 3 * 2 / 3 + 3 * 0.8) / 10
    expect_equal(sbsr_weighted_f1(pred, reference), 0.64)
    expect_equal(sbsr_macro_f1(pred, reference)[1, 1], (0.5 + 2 / 3 + 0.8) / 3)
    expect_equal(sbsr_weighted_f1(cbind(reference), reference), 1)
})

test_that("the summary of a model has the numbers worked out by hand", {
    points <- stand_in_points()
    # model a, point by point: right, right, wrong, wrong, right, right,
    # right, wrong, right (VS takes Cerrado), and the urban point left out
    pred_a <- c(
        "Cerrado", "Cerrado", "Cerradao", "Open_Cerrado", "Cerradao", "Cerradao",
        "Cerrado", "Cerrado", "Cerrado", "Pasture"
    )
    # model b is right at every point kept
    pred_b <- c(rep("Cerrado", 4), "Cerradao", "Cerradao", "Cerrado", "Open_Cerrado",
                "Mangrove", "Water")
    tasks <- data.frame(
        experiment = 1:2, round = 1L, percent = 1L, method = c("a", "b")
    )
    got <- sbsr_evaluation(tasks, cbind(pred_a, pred_b), points, stand_in_areas())
    expect_identical(names(got), c(
        "experiment", "round", "percent", "method", "label_year", "n_points",
        "n_correct", "accuracy", "accuracy_stratified", "macro_f1", "weighted_f1"
    ))
    expect_identical(got$label_year, c(2018L, 2018L))
    expect_identical(got$n_points, c(9L, 9L))
    expect_identical(got$n_correct, c(6L, 9L))
    expect_equal(got$accuracy, c(6 / 9, 1))
    # strata Primary_Cerrado (area 50) 2 of 4 right, Primary_Cerradao (40)
    # 2 of 2, VS (10) 2 of 3: 0.5 * 0.5 + 0.4 * 1 + 0.1 * 2 / 3 = 43/60
    expect_equal(got$accuracy_stratified, c(43 / 60, 1))
    # the F1 leaves out the VS reference and the urban point: Cerradao
    # 2 right of 3 predicted and 2 true, F1 0.8; Cerrado 3 of 4 and 5, F1
    # 2/3; Open_Cerrado 0 of 1 and 1, F1 0. Macro 22/45, and weighted
    # (2 * 0.8 + 5 * 2 / 3) / 8 = 37/60
    expect_equal(got$macro_f1, c(22 / 45, 1))
    expect_equal(got$weighted_f1, c(37 / 60, 1))
})

test_that("evaluate_models.R predicts the saved models once and scores them", {
    script <- test_path("..", "..", "analysis", "sbsr2027", "evaluate_models.R")
    script <- normalizePath(script)
    withr::local_dir(withr::local_tempdir())
    results_dir <- file.path("data", "results", "sbsr2027")
    models_dir <- file.path(results_dir, "models")
    dir.create(file.path(models_dir, "inputs"), recursive = TRUE)
    points <- stand_in_points()
    utils::write.csv(
        points, file.path(results_dir, "evaluation_2018_points.csv"), row.names = FALSE
    )
    utils::write.csv(
        stand_in_areas(), file.path(results_dir, "terraclass_areas_2018.csv"),
        row.names = FALSE
    )
    # series of two dates in the 6 bands and NDVI, written by sits
    bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
    series <- tibble::tibble(
        longitude = points$longitude, latitude = points$latitude,
        start_date = as.Date("2017-01-01"), end_date = as.Date("2018-12-01"),
        label = points$class_reference, cube = "stand-in",
        time_series = lapply(seq_len(nrow(points)), function(i) {
            ts <- tibble::tibble(Index = as.Date(c("2017-01-01", "2018-12-01")))
            for (band in c(bands6, "NDVI")) ts[[band]] <- c(i, i + 0.5) / 100
            ts
        })
    )
    class(series) <- c("sits", class(series))
    sits::sits_to_parquet(series, file.path(results_dir, "evaluation_2018_series.parquet"))
    # TESSERA (3i, 4i, 0, ...) of point i has unit length (0.6, 0.8, 0, ...)
    ae <- data.frame(
        label_year = points$label_year, id = points$id,
        ae_status = "valid", ae_pixels = 9L
    )
    ae_values <- t(vapply(seq_len(10), function(i) i + (0:63) / 100, numeric(64)))
    ae <- cbind(ae, stats::setNames(as.data.frame(ae_values), sprintf("A%02d", 0:63)))
    arrow::write_parquet(ae, file.path(results_dir, "evaluation_2018_alphaearth.parquet"))
    tt <- data.frame(label_year = points$label_year, id = points$id, status = "valid")
    tt_values <- t(vapply(seq_len(10), function(i) c(3 * i, 4 * i, rep(0, 126)), numeric(128)))
    tt <- cbind(tt, stats::setNames(as.data.frame(tt_values), sprintf("T%03d", 0:127)))
    arrow::write_parquet(tt, file.path(results_dir, "evaluation_2018_tessera.parquet"))
    saveRDS("stand-in encoder", file.path(models_dir, "inputs", "encoder_btwins.rds"))
    # three stand-in models, each a known prediction
    pred_a <- c(
        "Cerrado", "Cerrado", "Cerradao", "Open_Cerrado", "Cerradao", "Cerradao",
        "Cerrado", "Cerrado", "Cerrado", "Pasture"
    )
    pred_b <- c(rep("Cerrado", 4), "Cerradao", "Cerradao", "Cerrado", "Open_Cerrado",
                "Mangrove", "Water")
    models <- data.frame(
        experiment = c(1L, 2L, 1L), round = c(1L, 1L, 2L), percent = c(1L, 1L, 5L),
        method = c("btwins", "ts_tempcnn6", "tessera_unit_y")
    )
    preds <- list(pred_a, pred_b, pred_a)
    for (i in 1:3) {
        files <- sbsr_model_files(models_dir, models[i, ])
        dir.create(dirname(files[["rds"]]), recursive = TRUE, showWarnings = FALSE)
        saveRDS(list(pred = preds[[i]]), files[["rds"]])
        writeLines("{}", files[["json"]])
    }
    # stand-ins of the GPU, the encoder and the classifier, which record
    # what they were given
    seen <- new.env()
    env <- new.env()
    env$sbsr_require_gpu <- function(n_models = 1L) invisible(TRUE)
    env$sits_encode <- function(data, encoder, ...) {
        seen$encoders <- c(seen$encoders, encoder)
        attr(data, "encoded") <- TRUE
        data
    }
    env$sits_classify <- function(data, ml_model, ...) {
        seen$inputs <- c(seen$inputs, list(data))
        tibble::tibble(
            predicted = lapply(ml_model$pred, function(x) tibble::tibble(class = x))
        )
    }
    source(script, local = env)
    predictions_dir <- file.path(results_dir, "predictions")
    expect_length(list.files(predictions_dir, recursive = TRUE), 3L)
    for (i in 1:3) {
        p <- as.data.frame(arrow::read_parquet(sbsr_prediction_file(predictions_dir, models[i, ])))
        expect_identical(names(p), c("label_year", "id", "predicted"))
        expect_identical(p$id, points$id)
        expect_identical(as.character(p$predicted), preds[[i]])
    }
    # the encoder saved by the training encodes the series, once
    expect_identical(seen$encoders, "stand-in encoder")
    expect_length(seen$inputs, 3L)
    by_method <- stats::setNames(seen$inputs, vapply(seen$inputs, function(x) {
        if (isTRUE(attr(x, "encoded"))) {
            "btwins"
        } else if ("T000" %in% names(x$time_series[[1]])) {
            "tessera_unit_y"
        } else {
            "ts_tempcnn6"
        }
    }, ""))
    expect_setequal(names(by_method), models$method)
    expect_identical(setdiff(names(by_method$ts_tempcnn6$time_series[[1]]), "Index"), bands6)
    v <- unname(unlist(by_method$tessera_unit_y$time_series[[7]][sprintf("T%03d", 0:127)]))
    expect_equal(v, c(0.6, 0.8, rep(0, 126)), tolerance = 1e-12)
    expect_identical(by_method$tessera_unit_y$time_series[[7]]$Index, as.Date("2018-01-01"))
    # one row per model with predictions, in the order of the tasks
    got <- utils::read.csv(file.path(results_dir, "accuracy_evaluation_2018.csv"))
    expect_identical(got$method, c("btwins", "ts_tempcnn6", "tessera_unit_y"))
    expect_identical(got$n_correct, c(6L, 9L, 6L))
    expect_equal(got$accuracy_stratified, c(43 / 60, 1, 43 / 60))
    expect_equal(got$macro_f1, c(22 / 45, 1, 22 / 45))
    # a second run predicts nothing; a model trained again is predicted again
    times <- file.mtime(sbsr_prediction_file(predictions_dir, models))
    seen$inputs <- NULL
    source(script, local = env)
    expect_null(seen$inputs)
    expect_identical(file.mtime(sbsr_prediction_file(predictions_dir, models)), times)
    Sys.setFileTime(sbsr_model_files(models_dir, models[2, ])[["json"]], Sys.time() + 60)
    source(script, local = env)
    expect_length(seen$inputs, 1L)
    expect_identical(file.mtime(sbsr_prediction_file(predictions_dir, models[-2, ])), times[-2])
})
