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
