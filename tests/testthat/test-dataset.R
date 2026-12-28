# The names of the Hugging Face repositories and files that the scripts read:
# the data from hf_owner in dataset.R, the encoders pinned in one repository.

test_that("every data repository is built from hf_owner, and the encoders are pinned", {
    owner <- dataset_names$hf_owner
    expect_identical(dataset_names$dataset_repo, paste0(owner, "/samples-cerrado-sbsr2027"))
    expect_identical(dataset_names$models_repo, paste0(owner, "/models-cerrado-sbsr2027"))
    # the three encoders of the paper, as published at one revision
    expect_identical(dataset_names$encoders_repo, "rolfsimoes/encoders-cerrado-sbsr2027")
    expect_identical(dataset_names$encoders_revision, "831da612c5d6e7a5adf4f930f81c88cbca425698")
    expect_identical(dataset_names$encoder_sha256, c(
        btwins = "f0b3d1347fffc6211b0c305cb31343391d65c6a4a1b16d1c108287082515d0ac",
        vicreg = "7a558656d80458cf9b8c5cf887c5472f1eb872560857d47ed863bcb31624233c",
        lejepa = "011215b0c1c5796f7f25de4b8b95930d192a40e92c00067b467d4dbaf1dbc9ec"
    ))
    # another owner changes both data names, and not the encoders
    env <- new.env()
    lines <- readLines(dataset_file)
    lines[grep("^hf_owner <- ", lines)] <- 'hf_owner <- "someone"'
    eval(parse(text = lines), envir = env)
    expect_identical(env$dataset_repo, "someone/samples-cerrado-sbsr2027")
    expect_identical(env$models_repo, "someone/models-cerrado-sbsr2027")
    expect_identical(env$samples_file, dataset_names$samples_file)
    expect_identical(env$encoders_repo, "rolfsimoes/encoders-cerrado-sbsr2027")
    expect_identical(env$encoder_sha256, dataset_names$encoder_sha256)
})

test_that("the files of the dataset are those of the Hugging Face repository", {
    expect_identical(dataset_names$samples_file, "train/cerrado-labelled-samples.parquet")
    expect_identical(dataset_names$pretrain_file, "pretrain/cerrado-pretrain-2017-2024.parquet")
    expect_identical(unname(dataset_names$labelled_vectors_files), c(
        "train/cerrado-labelled-samples-alphaearth.parquet",
        "train/cerrado-labelled-samples-tessera.parquet"
    ))
    expect_identical(names(dataset_names$labelled_vectors_files), names(dataset_names$vectors_files))
    expect_identical(dataset_names$series_file, "evaluation/cerrado-evaluation-2018.parquet")
    expect_identical(unname(dataset_names$vectors_files), c(
        "evaluation/cerrado-evaluation-2018-alphaearth.parquet",
        "evaluation/cerrado-evaluation-2018-tessera.parquet"
    ))
})

test_that("no script names an owner, an old repository or the pinned revision", {
    scripts <- list.files(dirname(dataset_file), pattern = "[.]R$", full.names = TRUE)
    scripts <- scripts[basename(scripts) != "dataset.R"]
    expect_gt(length(scripts), 5L)
    for (script in scripts) {
        code <- sub("#.*$", "", readLines(script))
        expect_false(
            any(grepl("e-sensing|rolfsimoes|samples_cerrado|encoders_cerrado|fbcea998|831da612", code)),
            info = script
        )
    }
})

test_that("the files of the model repository are downloaded where the folders mirror them", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    dir.create(file.path(hub, "models", "experiment-1"), recursive = TRUE)
    writeLines("model", file.path(hub, "models", "experiment-1", "m.rds"))
    env <- new.env()
    sys.source(dataset_file, envir = env)
    env$download.file <- hub_download_file(hub, seen)
    dir <- file.path(withr::local_tempdir(), "models")
    file <- file.path(dir, "experiment-1", "m.rds")
    expect_identical(env$hf_fetch(file, dir, "models"), character(0))
    expect_identical(seen$downloads, "models/experiment-1/m.rds")
    expect_identical(readLines(file), "model")
    # a file that is not there is given back, with no partial file left
    other <- file.path(dir, "experiment-1", "n.rds")
    expect_identical(env$hf_fetch(other, dir, "models"), other)
    expect_identical(list.files(dirname(other)), "m.rds")
})

test_that("a failed download says why, a token and a longer timeout are sent, and the timeout is restored", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    dir.create(file.path(hub, "models"))
    writeLines("model", file.path(hub, "models", "m.rds"))
    env <- new.env()
    sys.source(dataset_file, envir = env)
    env$download.file <- hub_download_file(hub, seen)
    dest <- file.path(withr::local_tempdir(), "m.rds")
    withr::local_options(timeout = 60)
    withr::local_envvar(HF_TOKEN = "abc")
    expect_true(env$hf_download("models/m.rds", dest))
    expect_identical(seen$headers, c(Authorization = "Bearer abc"))
    expect_gte(seen$timeout, 600)
    expect_identical(getOption("timeout"), 60)
    # the text of the failure reaches the user
    expect_message(expect_false(env$hf_download("models/n.rds", dest)), "404 Not Found")
    expect_identical(getOption("timeout"), 60)
    # no token, no header
    withr::local_envvar(HF_TOKEN = "")
    env$hf_download("models/m.rds", dest)
    expect_null(seen$headers)
})

test_that("the sha256 of a file is the known value", {
    env <- new.env()
    sys.source(dataset_file, envir = env)
    # the test vector "abc" of FIPS 180-2
    file <- withr::local_tempfile()
    writeBin(charToRaw("abc"), file)
    known <- "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    expect_identical(env$file_sha256(file), known)
    expect_identical(env$file_sha256(tempfile()), NA_character_)
    # an R older than 4.5.0 has no tools::sha256sum() and takes digest
    skip_if_not_installed("digest")
    env$exists <- function(...) FALSE
    expect_identical(env$file_sha256(file), known)
})

# The environment of dataset.R with the stand-in of Hugging Face; an encoder
# put among the pinned ones is a known text, and its sha256 is given back
encoder_env <- function(hub, seen) {
    env <- new.env()
    sys.source(dataset_file, envir = env)
    env$download.file <- hub_download_file(hub, seen)
    env
}
put_encoder <- function(hub, content) {
    file <- file.path(tempfile(), "ssl_btwins_tcnn_model_2017_2024.rds")
    dir.create(dirname(file))
    saveRDS(content, file)
    hub_put_encoder(hub, file)
    dataset_names$file_sha256(file)
}

test_that("the URL of an encoder names the pinned repository, the revision and the file", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    env <- encoder_env(hub, seen)
    file <- file.path(withr::local_tempdir(), "encoders", "ssl_btwins_tcnn_model_2017_2024.rds")
    expect_message(expect_false(env$hf_fetch_encoder(file, "0123")), "404 Not Found")
    expect_identical(seen$urls, paste0(
        "https://huggingface.co/rolfsimoes/encoders-cerrado-sbsr2027/resolve/",
        "831da612c5d6e7a5adf4f930f81c88cbca425698/ssl_btwins_tcnn_model_2017_2024.rds"
    ))
    # no file is left by the failure
    expect_length(list.files(dirname(file), all.files = TRUE, no.. = TRUE), 0L)
})

test_that("a local encoder is used only with the pinned sha256, else the download replaces it", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    env <- encoder_env(hub, seen)
    pinned <- put_encoder(hub, "the pinned encoder")
    file <- file.path(withr::local_tempdir(), "ssl_btwins_tcnn_model_2017_2024.rds")
    # the pinned file in the folder: no download
    file.copy(file.path(hub, "pinned", basename(file)), file)
    expect_true(env$hf_fetch_encoder(file, pinned))
    expect_null(seen$downloads)
    # another file in the folder, as one pretrained again: replaced
    saveRDS("an encoder pretrained again", file)
    expect_true(suppressMessages(env$hf_fetch_encoder(file, pinned)))
    expect_identical(seen$downloads, basename(file))
    expect_identical(readRDS(file), "the pinned encoder")
    expect_identical(list.files(dirname(file)), basename(file))
})

test_that("a downloaded encoder of another sha256 is not kept", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    env <- encoder_env(hub, seen)
    put_encoder(hub, "a damaged encoder")
    dir <- file.path(withr::local_tempdir(), "encoders")
    file <- file.path(dir, "ssl_btwins_tcnn_model_2017_2024.rds")
    pinned <- "f0b3d1347fffc6211b0c305cb31343391d65c6a4a1b16d1c108287082515d0ac"
    expect_warning(expect_false(suppressMessages(env$hf_fetch_encoder(file, pinned))), "sha256")
    expect_length(list.files(dir, all.files = TRUE, no.. = TRUE), 0L)
    # a second call downloads again and does not take a left file as checked
    seen$downloads <- NULL
    expect_warning(expect_false(suppressMessages(env$hf_fetch_encoder(file, pinned))), "sha256")
    expect_length(seen$downloads, 1L)
    expect_length(list.files(dir, all.files = TRUE, no.. = TRUE), 0L)
})

test_that("a downloaded encoder that cannot be renamed is not kept, and says so", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    env <- encoder_env(hub, seen)
    pinned <- put_encoder(hub, "the pinned encoder")
    dir <- file.path(withr::local_tempdir(), "encoders")
    file <- file.path(dir, "ssl_btwins_tcnn_model_2017_2024.rds")
    # the rename of the checked download into its final name fails
    env$file.rename <- function(from, to) {
        if (endsWith(from, ".download")) FALSE else base::file.rename(from, to)
    }
    expect_warning(
        expect_false(suppressMessages(env$hf_fetch_encoder(file, pinned))), "could not rename"
    )
    expect_length(list.files(dir, all.files = TRUE, no.. = TRUE), 0L)
})

test_that("a download with a warning is shown, and a file of size 0 is a failure", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    dir.create(file.path(hub, "models"))
    writeLines("model", file.path(hub, "models", "m.rds"))
    file.create(file.path(hub, "models", "empty.rds"))
    env <- new.env()
    sys.source(dataset_file, envir = env)
    env$download.file <- hub_download_file(hub, seen)
    dest <- file.path(withr::local_tempdir(), "m.rds")
    seen$warn <- "models/m.rds"
    expect_message(expect_true(env$hf_download("models/m.rds", dest)), "length 5 != reported")
    expect_true(file.exists(dest))
    other <- file.path(dirname(dest), "empty.rds")
    expect_message(expect_false(env$hf_download("models/empty.rds", other)), "size 0")
    expect_false(file.exists(other))
})

test_that("a descriptor without the column file or without model metadata is refused", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    dir.create(file.path(hub, "descriptor"))
    env <- new.env()
    sys.source(dataset_file, envir = env)
    env$download.file <- hub_download_file(hub, seen)
    dir <- file.path(withr::local_tempdir(), "models")
    descriptor <- file.path(hub, "descriptor", "files.csv")
    utils::write.csv(data.frame(path = "models/a.json"), descriptor, row.names = FALSE)
    expect_error(env$hf_fetch_model_metadata(dir), "no column file")
    utils::write.csv(data.frame(file = "encoders/a.json"), descriptor, row.names = FALSE)
    expect_error(env$hf_fetch_model_metadata(dir), "no column file")
    # a descriptor that is not a table at all
    writeLines("", descriptor)
    expect_error(env$hf_fetch_model_metadata(dir), "no column file")
    expect_false(file.exists(file.path(dir, "files.csv")))
})

test_that("the descriptor is saved before the metadata move, and a move that fails is finished by the next run", {
    seen <- new.env()
    hub <- withr::local_tempdir()
    for (d in c("descriptor", "models")) dir.create(file.path(hub, d))
    names <- c("models/a.json", "models/b.json", "models/c.json")
    for (n in names) writeLines("{}", file.path(hub, n))
    utils::write.csv(data.frame(file = names), file.path(hub, "descriptor", "files.csv"), row.names = FALSE)
    env <- new.env()
    sys.source(dataset_file, envir = env)
    env$download.file <- hub_download_file(hub, seen)
    dir <- file.path(withr::local_tempdir(), "models")
    # the second move fails
    calls <- 0L
    env$file.rename <- function(from, to) {
        # the moves into dir, not the downloads into the folder next to it
        if (grepl("[.]json$", to) && !grepl("[.]download/", to)) {
            calls <<- calls + 1L
            if (calls == 2L) return(FALSE)
        }
        base::file.rename(from, to)
    }
    expect_error(suppressMessages(env$hf_fetch_model_metadata(dir)), "could not move")
    # the descriptor is there, the files that did not move wait outside
    expect_true(file.exists(file.path(dir, "files.csv")))
    expect_true(file.exists(file.path(dir, "a.json")))
    expect_true(file.exists(file.path(paste0(dir, ".download"), "b.json")))
    expect_true(file.exists(file.path(paste0(dir, ".download"), "c.json")))
    # the next run finishes the folder, with no download
    env$file.rename <- base::file.rename
    seen$downloads <- NULL
    env$hf_fetch_model_metadata(dir)
    expect_null(seen$downloads)
    expect_setequal(list.files(dir), c("a.json", "b.json", "c.json", "files.csv"))
    expect_false(dir.exists(paste0(dir, ".download")))
})
