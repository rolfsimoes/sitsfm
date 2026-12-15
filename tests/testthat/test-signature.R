# The scripts whose results depend on the version of sits check that the
# installed sits is the sits of the paper: 2.0.0 and its last internal function
scripts <- c("draw_samples.R", "pretrain_encoders.R", "train_models.R", "evaluate_models.R")

test_that("each script refuses a sits without the signature of the paper", {
    with_fn <- new.env()
    with_fn$.torch_threads_settable <- function() TRUE
    without_fn <- new.env()
    for (s in scripts) {
        fns <- script_functions(s)
        expect_true(fns$check_sits(with_fn, package_version("2.0.0")), label = s)
        expect_error(fns$check_sits(without_fn, package_version("2.0.0")), "sits 2.0.0", label = s)
        expect_error(fns$check_sits(with_fn, package_version("1.5.4")), "sits 2.0.0", label = s)
        expect_error(fns$check_sits(with_fn, package_version("2.0.1")), "sits 2.0.0", label = s)
    }
})

test_that("the scripts check the signature with the same function", {
    defs <- lapply(scripts, function(s) deparse(script_functions(s)$check_sits))
    for (i in seq_along(defs)[-1L]) {
        expect_identical(defs[[i]], defs[[1]], label = scripts[[i]])
    }
})

test_that("the sits of the tests has the signature", {
    expect_true(script_functions("draw_samples.R")$check_sits())
})
