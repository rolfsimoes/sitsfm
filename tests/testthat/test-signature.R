# The scripts whose results depend on the version of sits check that the
# installed sits is the sits of the paper: 2.0.0 and its last internal function
scripts <- c("draw_samples.R", "train_models.R", "evaluate_models.R")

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
    expect_identical(defs[[2]], defs[[1]])
    expect_identical(defs[[3]], defs[[1]])
})

test_that("the sits of the tests has the signature", {
    expect_true(script_functions("draw_samples.R")$check_sits())
})
