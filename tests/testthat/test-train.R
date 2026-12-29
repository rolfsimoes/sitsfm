# The functions and the run of train_models.R. The training is replaced by a
# stand-in that records what it was given, so no model is trained here.
percents <- c(1L, 5L, 10L, 15L, 20L, 25L, 50L, 75L, 100L)
methods <- c(
    "btwins", "vicreg", "lejepa", "ts_mlp6", "ts_tempcnn6", "ae_centre_y", "tessera_unit_y"
)
bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
# known values, made by sample.int(100000, n) after set.seed(seed) in base R
# 4.5.3, in another process
known_seeds <- function() {
    utils::read.csv(test_path("fixtures", "round_seeds.csv"))
}

test_that("the seeds of the rounds are drawn from the seed of the script", {
    fns <- script_functions("train_models.R")
    known <- known_seeds()
    set.seed(7L)
    before <- get(".Random.seed", envir = globalenv())
    for (seed in unique(known$seed)) {
        want <- known$round_seed[known$seed == seed]
        expect_identical(fns$round_seeds(seed, length(want)), as.integer(want))
    }
    expect_identical(get(".Random.seed", envir = globalenv()), before)
})

test_that("the task list has the 3,780 tasks and the file names of the paper", {
    fns <- script_functions("train_models.R")
    tasks <- fns$list_tasks(percents, 30L, methods)
    expect_identical(names(tasks), c("experiment", "round", "percent", "method"))
    expect_identical(nrow(tasks), 3780L)
    expect_false(anyDuplicated(tasks) > 0)
    # every 1% task first, then 5%; within a fraction round by round
    expect_true(all(tasks$percent[1:420] == 1L))
    expect_identical(tasks$method[1:7], methods)
    expect_identical(tasks$experiment[1:14], rep(1:2, each = 7))
    expect_identical(tasks$round[15], 2L)
    # names built by model_files() of train_tasks.R of the paper
    pick <- function(e, r, p, m) {
        which(tasks$experiment == e & tasks$round == r & tasks$percent == p & tasks$method == m)
    }
    rows <- c(
        pick(1, 1, 1, "btwins"), pick(2, 30, 100, "tessera_unit_y"),
        pick(1, 3, 15, "ts_tempcnn6")
    )
    expect_identical(rows[1:2], c(1L, 3780L))
    files <- fns$model_files("data/models", tasks[rows, ])
    expect_identical(files$rds, c(
        "data/models/experiment-1/round-01/experiment_1_round_01_btwins_p001.rds",
        "data/models/experiment-2/round-30/experiment_2_round_30_tessera_unit_y_p100.rds",
        "data/models/experiment-1/round-03/experiment_1_round_03_ts_tempcnn6_p015.rds"
    ))
    expect_identical(files$json, c(
        "data/models/experiment-1/round-01/experiment_1_round_01_btwins_p001.json",
        "data/models/experiment-2/round-30/experiment_2_round_30_tessera_unit_y_p100.json",
        "data/models/experiment-1/round-03/experiment_1_round_03_ts_tempcnn6_p015.json"
    ))
})

test_that("each method trains with the settings and the seed of the paper", {
    fns <- script_functions("train_models.R")
    seed <- fns$round_seeds(1524L, 2L)[[2L]]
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

# the test samples as Hugging Face gives them: the script numbers the rows
# itself, and the draws refer to those numbers
hf_samples <- function() {
    samples <- readRDS(system.file("extdata", "sbsr2027", "test_samples.rds", package = "sitsfm"))
    samples$id <- NULL
    samples
}
draws_dir <- file.path("data", "results", "sbsr2027", "draws")
models_dir <- file.path("data", "results", "sbsr2027", "models")
draw_file <- function(e, r) {
    file.path(draws_dir, paste0("experiment-", e), sprintf("round_%02d.csv", r))
}
# writes the draws of experiments e and rounds r made by draw_experiments(),
# with the seed of the round as draw_samples.R writes it
write_draws <- function(draw_fns, samples, seed = 27072017L, e = 1:2, r = 1:30) {
    numbered <- samples
    numbered$id <- seq_len(nrow(samples))
    draws <- draw_fns$draw_experiments(numbered, seed = seed, n_rounds = max(r))
    for (experiment in e) {
        for (round in r) {
            x <- draws$rounds[draws$rounds$experiment == experiment & draws$rounds$round == round, ]
            draw_fns$write_csv(x[c("id", "percent", "round_seed")], draw_file(experiment, round))
        }
    }
}
encoders_dir <- file.path("data", "results", "sbsr2027", "encoders")
# the encoders in the folder, pinned in the copy of dataset.R; each stand-in
# is the text the stand-in of sits_encode() passes on as the source of the input
write_encoders <- function(methods = c("btwins", "vicreg", "lejepa")) {
    dir.create(encoders_dir, recursive = TRUE, showWarnings = FALSE)
    for (method in methods) {
        file <- sprintf("ssl_%s_tcnn_model_2017_2024.rds", method)
        saveRDS(paste("encoder", file), file.path(encoders_dir, file))
        pin_encoders(file.path(encoders_dir, file))
    }
}
# runs train_models.R with stand-ins of Hugging Face, the encoders and the
# training, counting the calls in seen; no stand-in of the GPU is needed
run_script <- function(train_script, samples, seen, hub = tempfile()) {
    seen$n <- 0L
    seen$inputs <- 0L
    seen$downloads <- NULL
    env <- new.env()
    # the model repository: empty unless a test puts files in hub
    env$download.file <- hub_download_file(hub, seen)
    env$sits_from_hf <- function(repo, file, type) {
        if (type == "model") {
            stop("the encoders come from the folder or from download.file()")
        }
        if (repo == dataset_names$dataset_repo && file == dataset_names$samples_file) {
            return(samples)
        }
        if (repo != dataset_names$dataset_repo ||
            !file %in% dataset_names$labelled_vectors_files) {
            stop("unknown file ", repo, " ", file)
        }
        seen$inputs <- seen$inputs + 1L
        x <- samples
        x$time_series <- list(tibble::tibble(Index = as.Date("2018-01-01"), E1 = 1))
        x$source <- file
        x
    }
    env$sits_encode <- function(data, encoder, ...) {
        seen$inputs <- seen$inputs + 1L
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
    invisible(seen)
}

test_that("train_models.R trains each task once, on its draw and with its seed", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    # read before the change of folder, since test_path() is relative
    draw_fns <- script_functions("draw_samples.R")
    fns <- script_functions("train_models.R")
    samples <- hf_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    write_draws(draw_fns, samples)
    write_encoders()
    seen <- run_script(train_script, samples, new.env())
    tasks <- fns$list_tasks(percents, 30L, methods)
    files <- fns$model_files(models_dir, tasks)
    expect_identical(seen$n, 3780L)
    expect_true(all(file.exists(files$rds, files$json)))
    # no saved inputs and no partial files
    expect_length(list.files(models_dir, pattern = "[.]rds$", recursive = TRUE), 3780L)
    expect_length(list.files(models_dir, pattern = "[.]tmp$", recursive = TRUE), 0L)
    source_of <- c(
        btwins = "encoder ssl_btwins_tcnn_model_2017_2024.rds",
        vicreg = "encoder ssl_vicreg_tcnn_model_2017_2024.rds",
        lejepa = "encoder ssl_lejepa_tcnn_model_2017_2024.rds",
        ae_centre_y = dataset_names$labelled_vectors_files[["ae_centre_y"]],
        tessera_unit_y = dataset_names$labelled_vectors_files[["tessera_unit_y"]]
    )
    for (i in which(tasks$round <= 3L & tasks$percent %in% c(1L, 5L, 100L))) {
        task <- tasks[i, ]
        model <- readRDS(files$rds[[i]])
        meta <- jsonlite::read_json(files$json[[i]])
        draw <- utils::read.csv(draw_file(task$experiment, task$round))
        want <- draw$id[draw$percent <= task$percent]
        expect_identical(sort(model$ids), sort(want))
        expect_identical(meta$n_train, length(want))
        # every model of a round, at any fraction, gets the seed of its round
        expect_identical(model$seed, fns$round_seeds(27072017L, 30L)[[task$round]])
        if (task$method %in% c("ts_mlp6", "ts_tempcnn6")) {
            expect_identical(sort(model$bands), sort(bands6))
        } else {
            expect_identical(model$source, source_of[[task$method]])
        }
        # a model of an encoder names the md5 of the encoder it was trained on
        if (task$method %in% c("btwins", "vicreg", "lejepa")) {
            encoder <- file.path(encoders_dir, sprintf("ssl_%s_tcnn_model_2017_2024.rds", task$method))
            expect_identical(meta$encoder_md5, unname(tools::md5sum(encoder)))
        } else {
            expect_null(meta$encoder_md5)
        }
        expect_identical(
            c(meta$experiment, meta$round, meta$percent),
            c(task$experiment, task$round, task$percent)
        )
        expect_identical(meta$method, task$method)
        expect_identical(meta$round_seed, model$seed)
        expect_identical(meta$draw_md5, unname(tools::md5sum(draw_file(task$experiment, task$round))))
        expect_identical(meta$model_md5, unname(tools::md5sum(files$rds[[i]])))
    }
})

test_that("a new run trains only the tasks with no current model", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    draw_fns <- script_functions("draw_samples.R")
    fns <- script_functions("train_models.R")
    samples <- hf_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    write_draws(draw_fns, samples)
    write_encoders()
    seen <- run_script(train_script, samples, new.env())
    tasks <- fns$list_tasks(percents, 30L, methods)
    files <- fns$model_files(models_dir, tasks)
    json_md5 <- function() unname(tools::md5sum(files$json))
    # a run after a whole run trains nothing and builds no input
    before <- json_md5()
    run_script(train_script, samples, seen)
    expect_identical(seen$n, 0L)
    expect_identical(seen$inputs, 0L)
    expect_identical(json_md5(), before)
    # a model removed, a model changed after it was saved, metadata of another
    # seed, and a draw file changed after the training
    pick <- function(e, r, p, m) {
        which(tasks$experiment == e & tasks$round == r & tasks$percent == p & tasks$method == m)
    }
    removed <- pick(1, 3, 15, "btwins")
    changed <- pick(2, 7, 100, "ts_tempcnn6")
    reseeded <- pick(1, 9, 1, "tessera_unit_y")
    # a model of the old seed scheme: its round seed is not the current one
    old_scheme <- pick(2, 2, 5, "ts_mlp6")
    unlink(c(files$rds[[removed]], files$json[[removed]]))
    saveRDS(list(other = TRUE), files$rds[[changed]])
    meta <- jsonlite::read_json(files$json[[reseeded]])
    meta$seed <- 1525L
    jsonlite::write_json(meta, files$json[[reseeded]], auto_unbox = TRUE, pretty = TRUE, digits = NA)
    meta <- jsonlite::read_json(files$json[[old_scheme]])
    meta$round_seed <- NULL
    jsonlite::write_json(meta, files$json[[old_scheme]], auto_unbox = TRUE, pretty = TRUE, digits = NA)
    # the draw keeps the seed of its round, and loses its last sample of 100%
    draw <- utils::read.csv(draw_file(2L, 4L))
    draw <- draw[-max(which(draw$percent == 100L)), ]
    draw_fns$write_csv(draw, draw_file(2L, 4L))
    redrawn <- which(tasks$experiment == 2L & tasks$round == 4L)
    again <- c(removed, changed, reseeded, old_scheme, redrawn)
    expect_length(unique(again), 67L)
    before <- json_md5()
    run_script(train_script, samples, seen)
    expect_identical(seen$n, 67L)
    after <- json_md5()
    # the model changed after it was saved comes back the same, so its rds is
    # checked; the metadata of the others change
    expect_named(readRDS(files$rds[[changed]]), c("ids", "bands", "source", "seed"))
    others <- setdiff(again, changed)
    expect_true(all(is.na(before[others]) | before[others] != after[others]))
    expect_identical(after[-again], before[-again])
    # the models trained again are those of their current draw and seed
    draw <- utils::read.csv(draw_file(2L, 4L))
    for (i in again) {
        meta <- jsonlite::read_json(files$json[[i]])
        task <- tasks[i, ]
        expect_identical(meta$seed, 27072017L)
        expect_identical(meta$round_seed, fns$round_seeds(27072017L, 30L)[[task$round]])
        expect_identical(meta$model_md5, unname(tools::md5sum(files$rds[[i]])))
        expect_identical(
            meta$draw_md5, unname(tools::md5sum(draw_file(task$experiment, task$round)))
        )
    }
    model <- readRDS(files$rds[[pick(2, 4, 100, "btwins")]])
    expect_identical(sort(model$ids), sort(draw$id))
    model <- readRDS(files$rds[[pick(2, 4, 1, "btwins")]])
    expect_identical(sort(model$ids), sort(draw$id[draw$percent <= 1L]))
})

# the pinned repository and revision, as the stop messages name them
pinned_in <- "e-sensing/encoders-cerrado-sbsr2027 at 831da612c5d6e7a5adf4f930f81c88cbca425698"

test_that("a missing encoder stops the run before any model", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    draw_fns <- script_functions("draw_samples.R")
    samples <- hf_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    write_draws(draw_fns, samples)
    write_encoders(c("btwins", "lejepa"))
    seen <- new.env()
    expect_error(
        suppressMessages(run_script(train_script, samples, seen)), pinned_in, fixed = TRUE
    )
    expect_identical(seen$n, 0L)
    expect_false(dir.exists(models_dir))
})

test_that("an encoder pinned again trains again the models of its method, and only them", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    draw_fns <- script_functions("draw_samples.R")
    fns <- script_functions("train_models.R")
    samples <- hf_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    write_draws(draw_fns, samples)
    write_encoders()
    seen <- run_script(train_script, samples, new.env())
    tasks <- fns$list_tasks(percents, 30L, methods)
    files <- fns$model_files(models_dir, tasks)
    before <- unname(tools::md5sum(files$json))
    # another file of VICReg in the folder, and pinned
    encoder <- file.path(encoders_dir, "ssl_vicreg_tcnn_model_2017_2024.rds")
    saveRDS("encoder of VICReg pinned again", encoder)
    pin_encoders(encoder)
    run_script(train_script, samples, seen)
    vicreg <- which(tasks$method == "vicreg")
    expect_length(vicreg, 540L)
    expect_identical(seen$n, 540L)
    after <- unname(tools::md5sum(files$json))
    expect_true(all(after[vicreg] != before[vicreg]))
    expect_identical(after[-vicreg], before[-vicreg])
    for (i in vicreg[c(1L, 270L, 540L)]) {
        expect_identical(readRDS(files$rds[[i]])$source, "encoder of VICReg pinned again")
        expect_identical(
            jsonlite::read_json(files$json[[i]])$encoder_md5, unname(tools::md5sum(encoder))
        )
    }
})

test_that("an encoder missing in the folder is downloaded from the pinned repository", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    draw_fns <- script_functions("draw_samples.R")
    samples <- hf_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    write_draws(draw_fns, samples)
    write_encoders()
    # the encoder of VICReg is in the pinned repository, not in the folder
    local_vicreg <- file.path(encoders_dir, "ssl_vicreg_tcnn_model_2017_2024.rds")
    hub <- file.path(getwd(), "hub")
    hub_put_encoder(hub, local_vicreg)
    wanted <- unname(tools::md5sum(local_vicreg))
    unlink(local_vicreg)
    seen <- suppressMessages(run_script(train_script, samples, new.env(), hub = hub))
    expect_identical(seen$downloads, "ssl_vicreg_tcnn_model_2017_2024.rds")
    expect_identical(unname(tools::md5sum(local_vicreg)), wanted)
    expect_identical(seen$n, 3780L)
    # the models of the encoder name the md5 of the downloaded file
    json <- list.files(models_dir, pattern = "_vicreg_p001[.]json$", recursive = TRUE, full.names = TRUE)
    expect_length(json, 60L)
    expect_identical(jsonlite::read_json(json[[1]])$encoder_md5, wanted)
    # a second run finds every encoder and asks for nothing
    seen <- run_script(train_script, samples, seen, hub = hub)
    expect_null(seen$downloads)
    expect_identical(seen$n, 0L)
})

test_that("a local encoder with another sha256 is replaced by the download", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    draw_fns <- script_functions("draw_samples.R")
    samples <- hf_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    write_draws(draw_fns, samples)
    write_encoders()
    # the pinned file of VICReg is in the repository; the folder has another
    local_vicreg <- file.path(encoders_dir, "ssl_vicreg_tcnn_model_2017_2024.rds")
    hub <- file.path(getwd(), "hub")
    hub_put_encoder(hub, local_vicreg)
    wanted <- unname(tools::md5sum(local_vicreg))
    saveRDS("encoder of VICReg pretrained again", local_vicreg)
    seen <- suppressMessages(run_script(train_script, samples, new.env(), hub = hub))
    expect_identical(seen$downloads, "ssl_vicreg_tcnn_model_2017_2024.rds")
    expect_identical(unname(tools::md5sum(local_vicreg)), wanted)
    expect_identical(seen$n, 3780L)
    json <- list.files(
        models_dir, pattern = "_vicreg_p100[.]json$", recursive = TRUE, full.names = TRUE
    )
    expect_length(json, 60L)
    expect_identical(jsonlite::read_json(json[[20]])$encoder_md5, wanted)
    model <- readRDS(sub("[.]json$", ".rds", json[[20]]))
    expect_identical(model$source, "encoder ssl_vicreg_tcnn_model_2017_2024.rds")
})

test_that("a downloaded encoder of another sha256 is not kept and stops the run", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    draw_fns <- script_functions("draw_samples.R")
    samples <- hf_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    write_draws(draw_fns, samples)
    write_encoders()
    # the repository serves a file of VICReg that is not the pinned one
    local_vicreg <- file.path(encoders_dir, "ssl_vicreg_tcnn_model_2017_2024.rds")
    unlink(local_vicreg)
    hub <- file.path(getwd(), "hub")
    damaged <- file.path(tempfile(), basename(local_vicreg))
    dir.create(dirname(damaged))
    saveRDS("a damaged encoder", damaged)
    hub_put_encoder(hub, damaged)
    seen <- new.env()
    expect_warning(
        expect_error(
            suppressMessages(run_script(train_script, samples, seen, hub = hub)),
            pinned_in, fixed = TRUE
        ),
        "sha256"
    )
    expect_identical(seen$downloads, "ssl_vicreg_tcnn_model_2017_2024.rds")
    expect_identical(seen$n, 0L)
    expect_length(list.files(encoders_dir, pattern = "vicreg", all.files = TRUE), 0L)
    expect_false(dir.exists(models_dir))
})

test_that("the draw files carry the seed of their round, and another seed stops the run", {
    train_script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "train_models.R"))
    draw_fns <- script_functions("draw_samples.R")
    samples <- hf_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    write_encoders()
    # the files as draw_samples.R writes them: pool, then id, percent, round_seed
    numbered <- samples
    numbered$id <- seq_len(nrow(samples))
    draws <- draw_fns$draw_experiments(numbered, seed = 27072017L, n_rounds = 30L)
    draw_fns$write_rounds(draws, draws_dir)
    expect_identical(names(utils::read.csv(file.path(draws_dir, "experiment-1", "pool.csv"))), "id")
    for (e in 1:2) {
        for (r in c(1L, 10L)) {
            draw <- utils::read.csv(draw_file(e, r))
            expect_identical(names(draw), c("id", "percent", "round_seed"))
            expect_true(all(draw$round_seed == paper_round_seeds[[r]]))
        }
    }
    # a draw of another seed: the run stops before any model and names it
    write_draws(draw_fns, samples, seed = 1524L, e = 2L, r = 4L)
    seen <- new.env()
    expect_error(run_script(train_script, samples, seen), draw_file(2L, 4L), fixed = TRUE)
    expect_identical(seen$n, 0L)
    expect_false(dir.exists(models_dir))
    # a draw without the column, as the files of the old scheme
    write_draws(draw_fns, samples)
    draw <- utils::read.csv(draw_file(1L, 7L))
    draw_fns$write_csv(draw[c("id", "percent")], draw_file(1L, 7L))
    expect_error(run_script(train_script, samples, seen), draw_file(1L, 7L), fixed = TRUE)
    expect_identical(seen$n, 0L)
    # a draw file of size 0 is named too
    write_draws(draw_fns, samples)
    file.create(draw_file(2L, 9L))
    expect_error(run_script(train_script, samples, seen), draw_file(2L, 9L), fixed = TRUE)
    expect_identical(seen$n, 0L)
    expect_false(dir.exists(models_dir))
})

test_that("evaluate and score hold identical copies of round_seeds() and of their checks", {
    train <- deparse(script_functions("train_models.R")$round_seeds)
    evaluate <- script_functions("evaluate_models.R")
    score <- script_functions("score_models.R")
    expect_identical(deparse(evaluate$round_seeds), train)
    expect_identical(deparse(score$round_seeds), train)
    copies <- c(
        "check_seeds", "check_draw_md5", "pinned_encoder_md5", "check_encoder_md5", "encoder_files"
    )
    for (name in copies) {
        expect_true(is.function(evaluate[[name]]), label = name)
        expect_identical(deparse(score[[name]]), deparse(evaluate[[name]]), label = name)
    }
})
