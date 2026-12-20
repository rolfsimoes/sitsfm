# The functions and the run of pretrain_encoders.R. The pretraining is
# replaced by a stand-in that records what it was given, so no encoder is
# trained here.

# the argument that only one of the three SSL functions of sits has
ssl_kind <- function(rl_method) {
    env <- environment(rl_method)
    kinds <- c(btwins = "bt_lambda", vicreg = "sim_coeff", lejepa = "lj_lambda")
    names(kinds)[vapply(kinds, exists, logical(1L), envir = env, inherits = FALSE)]
}

test_that("each encoder pretrains with the settings and the seed of the paper", {
    fns <- script_functions("pretrain_encoders.R")
    for (method in c("btwins", "vicreg", "lejepa")) {
        rl <- fns$ssl_method(method, seed = 5L, epochs = 7L)
        env <- environment(rl)
        expect_identical(ssl_kind(rl), method)
        expect_identical(env$seed, 5L)
        expect_identical(env$epochs, 7L)
        expect_equal(env$embedding_dim, 64)
        expect_equal(env$batch_size, 2048)
    }
    expect_error(fns$ssl_method("mae", seed = 5L, epochs = 7L), "unknown method")
})

test_that("pretraining, training and evaluation name the encoder files alike", {
    defs <- lapply(
        c("pretrain_encoders.R", "train_models.R", "evaluate_models.R"),
        function(s) deparse(script_functions(s)$encoder_files)
    )
    expect_identical(defs[[2]], defs[[1]])
    expect_identical(defs[[3]], defs[[1]])
    files <- script_functions("pretrain_encoders.R")$encoder_files("enc", "vicreg")
    expect_identical(files, list(
        rds = file.path("enc", "ssl_vicreg_tcnn_model_2017_2024.rds"),
        json = file.path("enc", "ssl_vicreg_tcnn_model_2017_2024.json")
    ))
})

test_that("an encoder is saved whole, its metadata after it", {
    fns <- script_functions("pretrain_encoders.R")
    dir <- withr::local_tempdir()
    files <- fns$encoder_files(file.path(dir, "encoders"), "lejepa")
    fns$save_encoder(list(weights = 1:3), files, list(method = "lejepa", seed = 9L))
    meta <- jsonlite::read_json(files$json)
    expect_identical(meta$encoder_md5, unname(tools::md5sum(files$rds)))
    expect_identical(readRDS(files$rds), list(weights = 1:3))
    expect_true(file.mtime(files$json) >= file.mtime(files$rds))
    expect_length(list.files(dirname(files$rds), pattern = "[.]tmp$"), 0L)
    # done only with the seed of the script and the md5 of the saved encoder
    expect_true(fns$encoder_done(files, 9L))
    expect_false(fns$encoder_done(files, 10L))
    saveRDS(list(weights = 4:6), files$rds)
    expect_false(fns$encoder_done(files, 9L))
    expect_false(fns$encoder_done(fns$encoder_files(dir, "btwins"), 9L))
})

pretrain_script <- function() {
    normalizePath(test_path("..", "..", "analysis", "sbsr2027", "pretrain_encoders.R"))
}
encoders_dir <- file.path("data", "results", "sbsr2027", "encoders")
# the test samples as the pretraining set of Hugging Face
pretrain_samples <- function() {
    samples <- readRDS(system.file("extdata", "sbsr2027", "test_samples.rds", package = "sitsfm"))
    samples$id <- NULL
    samples
}
# runs pretrain_encoders.R with stand-ins of Hugging Face and of the
# pretraining, counting the calls in seen; n replaces the number of series
# the script expects, since the test samples are not the 647,967 of the paper
run_pretrain <- function(script, samples, seen, n = nrow(samples)) {
    seen$n <- 0L
    seen$reads <- 0L
    seen$calls <- list()
    lines <- readLines(script)
    at <- grep("^n_pretrain <- ", lines)
    stopifnot(length(at) == 1L)
    lines[[at]] <- sprintf("n_pretrain <- %dL", n)
    env <- new.env()
    env$sits_from_hf <- function(repo, file, type) {
        stopifnot(
            repo == dataset_names$dataset_repo,
            file == dataset_names$pretrain_file,
            type == "dataset"
        )
        seen$reads <- seen$reads + 1L
        samples
    }
    env$sits_pre_train <- function(samples, rl_method) {
        seen$n <- seen$n + 1L
        call <- list(
            kind = ssl_kind(rl_method), seed = environment(rl_method)$seed,
            epochs = environment(rl_method)$epochs, n_samples = nrow(samples),
            bands = setdiff(names(samples$time_series[[1]]), "Index")
        )
        seen$calls <- c(seen$calls, list(call))
        call
    }
    eval(parse(text = lines), envir = env)
    invisible(seen)
}

test_that("pretrain_encoders.R pretrains each encoder once, with the seed of the paper", {
    script <- pretrain_script()
    fns <- script_functions("pretrain_encoders.R")
    samples <- pretrain_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    seen <- run_pretrain(script, samples, new.env())
    expect_identical(seen$n, 3L)
    expect_identical(seen$reads, 1L)
    bands6 <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22")
    for (method in c("btwins", "vicreg", "lejepa")) {
        files <- fns$encoder_files(encoders_dir, method)
        encoder <- readRDS(files$rds)
        meta <- jsonlite::read_json(files$json)
        expect_identical(encoder$kind, method)
        expect_identical(encoder$seed, 27072017L)
        expect_identical(encoder$epochs, 150L)
        expect_identical(encoder$n_samples, nrow(samples))
        expect_setequal(encoder$bands, bands6)
        expect_identical(meta$method, method)
        expect_identical(meta$seed, 27072017L)
        expect_identical(meta$epochs, 150L)
        expect_identical(meta$n_samples, nrow(samples))
        expect_identical(meta$encoder_md5, unname(tools::md5sum(files$rds)))
    }
    expect_length(list.files(encoders_dir, pattern = "[.]rds$"), 3L)
    expect_length(list.files(encoders_dir, pattern = "[.]tmp$"), 0L)
})

test_that("a pretraining set of another size stops the run before any encoder", {
    script <- pretrain_script()
    samples <- pretrain_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    seen <- new.env()
    expect_error(run_pretrain(script, samples, seen, n = 647967L), "647967")
    expect_identical(seen$n, 0L)
    expect_false(dir.exists(encoders_dir) && length(list.files(encoders_dir)) > 0L)
})

test_that("a new run pretrains only the encoders that are not current", {
    script <- pretrain_script()
    fns <- script_functions("pretrain_encoders.R")
    samples <- pretrain_samples()
    withr::local_dir(withr::local_tempdir())
    copy_dataset()
    seen <- run_pretrain(script, samples, new.env())
    files <- lapply(c(btwins = "btwins", vicreg = "vicreg", lejepa = "lejepa"),
        function(m) fns$encoder_files(encoders_dir, m))
    json_md5 <- function() vapply(files, function(f) unname(tools::md5sum(f$json)), "")
    # a run after a whole run pretrains nothing and reads no samples
    before <- json_md5()
    run_pretrain(script, samples, seen)
    expect_identical(seen$n, 0L)
    expect_identical(seen$reads, 0L)
    expect_identical(json_md5(), before)
    # an encoder removed, and an encoder changed after it was saved
    unlink(c(files$btwins$rds, files$btwins$json))
    saveRDS(list(other = TRUE), files$lejepa$rds)
    run_pretrain(script, samples, seen)
    expect_identical(seen$n, 2L)
    expect_setequal(vapply(seen$calls, `[[`, "", "kind"), c("btwins", "lejepa"))
    expect_identical(json_md5()[["vicreg"]], before[["vicreg"]])
    expect_identical(readRDS(files$lejepa$rds)$kind, "lejepa")
    # metadata of another seed
    meta <- jsonlite::read_json(files$vicreg$json)
    meta$seed <- 1524L
    jsonlite::write_json(meta, files$vicreg$json, auto_unbox = TRUE, pretty = TRUE, digits = NA)
    run_pretrain(script, samples, seen)
    expect_identical(seen$n, 1L)
    expect_identical(seen$calls[[1]]$kind, "vicreg")
    expect_identical(jsonlite::read_json(files$vicreg$json)$seed, 27072017L)
})
