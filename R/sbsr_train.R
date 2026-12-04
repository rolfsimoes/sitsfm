#' @title Tasks of the experiments
#' @name sbsr_tasks
#' @description One task per experiment, round, fraction and method, in the
#' order of the training of the paper: every task of a fraction before the
#' next one, so the small fractions, which vary most between draws, end
#' first. The order does not change a model, since the seed of a task
#' depends only on its round and fraction.
#' @param percents Training fractions, in percent.
#' @param n_rounds Number of rounds.
#' @param methods Methods.
#' @return A data frame with `experiment`, `round`, `percent` and `method`.
sbsr_tasks <- function(percents, n_rounds, methods) {
    tasks <- expand.grid(
        method = methods, experiment = 1:2, round = seq_len(n_rounds),
        percent = as.integer(percents), stringsAsFactors = FALSE
    )
    rows <- order(
        tasks$percent, tasks$round, tasks$experiment, match(tasks$method, methods)
    )
    tasks <- data.frame(tasks[rows, c("experiment", "round", "percent", "method")])
    rownames(tasks) <- NULL
    tasks
}

#' @title Paths of the model of a task and of its metadata
#' @name sbsr_model_files
#' @description The layout of the models of the paper.
#' @param dir Folder of the models.
#' @param task Tasks, from `sbsr_tasks()`, or a list with `experiment`,
#' `round`, `percent` and `method`.
#' @return A list with the paths of the model (`rds`) and of its metadata
#' (`json`), one per task.
sbsr_model_files <- function(dir, task) {
    name <- sprintf(
        "%s/experiment-%d/round-%02d/experiment_%d_round_%02d_%s_p%03d",
        dir, task$experiment, task$round,
        task$experiment, task$round, task$method, task$percent
    )
    list(rds = paste0(name, ".rds"), json = paste0(name, ".json"))
}

# TRUE when torch sees a GPU; FALSE also when torch is not installed
.sbsr_cuda_available <- function() {
    requireNamespace("torch", quietly = TRUE) &&
        isTRUE(tryCatch(torch::cuda_is_available(), error = function(e) FALSE))
}

#' @title Stop when there are models to run and no GPU
#' @name sbsr_require_gpu
#' @description The models of the paper were trained on the GPU, and the MLP
#' trained on the CPU does not give the same models, so the training, the
#' encoding and the prediction run on the GPU only.
#' @param n_models Number of models to train or predict; with none, no GPU
#' is needed.
#' @return `TRUE`, invisibly.
sbsr_require_gpu <- function(n_models = 1L) {
    if (n_models > 0L && !.sbsr_cuda_available()) {
        stop(
            "torch sees no GPU; the models of the paper train and predict ",
            "on the GPU only", call. = FALSE
        )
    }
    invisible(TRUE)
}

#' @title Threads of torch within the CPU quota
#' @name sbsr_threads
#' @description In a container torch starts one thread per visible core,
#' which can be many more than the CPU quota; the GPU then waits for the
#' CPU. Reads the quota of the cgroup (v2 `cpu.max`, or v1 quota over
#' period), or takes the number of cores when there is no quota.
#' @param workers Number of models run at the same time.
#' @param cgroup_dir Folder of the cgroup.
#' @return The number of threads of each worker, at least 1.
sbsr_threads <- function(workers = 1L, cgroup_dir = "/sys/fs/cgroup") {
    cores <- parallel::detectCores()
    read_num <- function(path) {
        if (!file.exists(path)) {
            return(NA_real_)
        }
        suppressWarnings(as.numeric(strsplit(readLines(path, n = 1L), " ")[[1L]]))
    }
    v2 <- read_num(file.path(cgroup_dir, "cpu.max"))
    if (length(v2) == 2L && !anyNA(v2)) {
        quota <- v2[[1L]] / v2[[2L]]
    } else {
        q <- read_num(file.path(cgroup_dir, "cpu", "cpu.cfs_quota_us"))
        p <- read_num(file.path(cgroup_dir, "cpu", "cpu.cfs_period_us"))
        quota <- if (!anyNA(c(q, p)) && q > 0 && p > 0) q / p else NA_real_
    }
    quota <- if (is.na(quota)) cores else max(1, min(floor(quota), cores))
    as.integer(max(1L, as.integer(quota) %/% workers))
}

#' @title Training method of a method of the paper
#' @name sbsr_ml_method
#' @description TempCNN with the defaults of `sits`, and the MLP with
#' `min_delta` 0.005 and 150 epochs, both with batches of 128, so no method
#' trains with smaller batches than the others. The encoders, AlphaEarth and
#' TESSERA train the MLP on their embeddings.
#' @param method Method of the paper.
#' @param seed Seed of the training, from `sbsr_task_seed()`.
#' @return A training method for `sits::sits_train()`.
sbsr_ml_method <- function(method, seed) {
    if (identical(method, "ts_tempcnn6")) {
        return(sits::sits_tempcnn(batch_size = 128, seed = seed))
    }
    if (!method %in% names(.sbsr_method_names)) {
        stop("unknown method ", method, call. = FALSE)
    }
    sits::sits_mlp(min_delta = 0.005, epochs = 150, batch_size = 128, seed = seed)
}

#' @title Build a value once and save it
#' @name sbsr_saved
#' @description `value` is evaluated only when `file` is missing; it is then
#' saved under a temporary name and renamed. Later calls read the saved
#' file, so a resumed run uses the same value, even when building it again
#' would give another one, as an encoding on the GPU can.
#' @param file Path of the rds file.
#' @param value Expression that builds the value.
#' @return The value, as read from `file`.
sbsr_saved <- function(file, value) {
    if (!file.exists(file)) {
        dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
        tmp <- paste0(file, ".tmp")
        saveRDS(value, tmp)
        file.rename(tmp, file)
    }
    readRDS(file)
}

#' @title Give the samples an input built from them
#' @name sbsr_same_samples
#' @description Stops unless the input has the samples in their order: the
#' same number, labels and coordinates. Then it takes their `id`, the row
#' number the draws refer to.
#' @param x Input built from the samples, as the samples encoded or the
#' embeddings of Hugging Face.
#' @param samples Labelled samples, with `id`.
#' @return `x` with the `id` of the samples.
sbsr_same_samples <- function(x, samples) {
    same <- nrow(x) == nrow(samples) &&
        identical(unname(as.character(x$label)), unname(as.character(samples$label))) &&
        max(abs(c(x$longitude - samples$longitude, x$latitude - samples$latitude))) < 1e-6
    if (!same) {
        stop("the input has not the samples in their order", call. = FALSE)
    }
    x$id <- samples$id
    x
}

#' @title Identity of the model of a task
#' @name sbsr_model_identity
#' @description What makes a saved model the model of a task: the task, its
#' seed, the versions of torch, luz and R, and the md5 of its input and of
#' its draw. The build of `sits` is kept but not compared, so a change of
#' `sits` that touches only threads does not train the models again.
#' @param task One task, from `sbsr_tasks()`.
#' @param seed Seed of the experiments.
#' @param input_md5 md5 of the input file of the method.
#' @param draw_md5 md5 of the draw file of the round.
#' @return A list for `sbsr_model_done()` and `sbsr_save_model()`.
sbsr_model_identity <- function(task, seed, input_md5, draw_md5) {
    sits <- utils::packageDescription("sits")
    list(
        experiment = task$experiment, round = task$round,
        percent = task$percent, method = task$method,
        rng = list(
            kind = "L'Ecuyer-CMRG", seed = seed,
            stream = task$round, substream = task$percent
        ),
        sits_version = sits$Version,
        sits_sha = c(sits$RemoteSha, sits$GithubSHA1, "no-sha")[[1L]],
        torch_version = as.character(utils::packageVersion("torch")),
        luz_version = as.character(utils::packageVersion("luz")),
        r_version = R.version$version.string,
        input_md5 = input_md5, draw_md5 = draw_md5
    )
}

# JSON turns integers and strings into the same text, so both sides are
# compared as text
.sbsr_same_value <- function(a, b) {
    identical(as.character(unlist(a)), as.character(unlist(b))) &&
        identical(names(unlist(a)), names(unlist(b)))
}

#' @title Is the model of a task saved?
#' @name sbsr_model_done
#' @description A model is saved when its file has the md5 written in its
#' metadata and reads back, and the metadata have its identity.
#' @param dir Folder of the models.
#' @param identity Identity of the model, from `sbsr_model_identity()`.
#' @return `TRUE` or `FALSE`.
sbsr_model_done <- function(dir, identity) {
    files <- sbsr_model_files(dir, identity)
    if (!all(file.exists(c(files$rds, files$json)))) {
        return(FALSE)
    }
    meta <- tryCatch(jsonlite::read_json(files$json), error = function(e) NULL)
    if (is.null(meta)) {
        return(FALSE)
    }
    want <- identity[setdiff(names(identity), c("sits_version", "sits_sha"))]
    same <- vapply(
        names(want), function(key) .sbsr_same_value(meta[[key]], want[[key]]), logical(1)
    )
    if (!all(same) ||
        !.sbsr_same_value(meta$model_md5, unname(tools::md5sum(files$rds)))) {
        return(FALSE)
    }
    !is.null(tryCatch(readRDS(files$rds), error = function(e) NULL))
}

#' @title Save the model of a task with its metadata
#' @name sbsr_save_model
#' @description Writes the model and its metadata under temporary names and
#' renames the model first: a model renamed without its new metadata fails
#' the md5 check of `sbsr_model_done()`, so a stopped run trains it again.
#' @param model Model trained by `sits::sits_train()`.
#' @param dir Folder of the models.
#' @param identity Identity of the model, from `sbsr_model_identity()`.
#' @param n_train Number of training samples.
#' @return The path of the model, invisibly.
sbsr_save_model <- function(model, dir, identity, n_train) {
    files <- sbsr_model_files(dir, identity)
    dir.create(dirname(files$rds), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(c(files$rds, files$json), ".tmp")
    saveRDS(model, tmp[[1L]])
    meta <- c(identity, list(
        n_train = n_train,
        trained_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
        model_md5 = unname(tools::md5sum(tmp[[1L]]))
    ))
    jsonlite::write_json(
        meta, tmp[[2L]], auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null"
    )
    file.rename(tmp[[1L]], files$rds)
    file.rename(tmp[[2L]], files$json)
    message(sprintf(
        "experiment %d round %d %s %d%%: trained on %d samples",
        identity$experiment, identity$round, identity$method, identity$percent, n_train
    ))
    invisible(files$rds)
}
