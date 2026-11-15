test_that("macro F1 is the mean of the class F1, by hand", {
    # Reference A A A B. Model 1 predicts A A B B: A has TP 2, predicted 2,
    # true 3, F1 4/5; B has TP 1, predicted 2, true 1, F1 2/3.
    # Model 2 predicts C A A A: A has F1 2/3 and B has F1 0.
    pred <- cbind(c("A", "A", "B", "B"), c("C", "A", "A", "A"))
    reference <- c("A", "A", "A", "B")
    got <- sbsr_macro_f1(pred, reference)
    expect_equal(got[1, 1], (4 / 5 + 2 / 3) / 2)
    expect_equal(got[2, 1], (2 / 3 + 0) / 2)
    # weights 2 1 0 1 count point 1 twice and leave point 3 out: for model 1
    # both classes have F1 1
    got <- sbsr_macro_f1(pred, reference, weights = cbind(c(2, 1, 0, 1)))
    expect_equal(got[1, 1], 1)
})

test_that("the reference class follows the classes of the models", {
    got <- sbsr_reference_class(
        c("Pastagem", "A_Temp1ciclo", "Cerrado", "VS", "Mineracao")
    )
    expect_identical(got, c("Pasture", "Annual_Crop", "Cerrado", NA, NA))
    expect_error(sbsr_reference_class("Unknown"), "outside the mapping")
})

test_that("a resample keeps the size of each stratum and its spread", {
    set.seed(1)
    stratum <- rep(c("s1", "s2", "s3"), c(400L, 100L, 30L))
    w <- sbsr_stratum_resamples(stratum, 3000L)
    for (s in unique(stratum)) {
        expect_true(all(colSums(w[stratum == s, , drop = FALSE]) == sum(stratum == s)))
    }
    # sd of a share against the closed formula of stratified sampling
    right <- as.double(rep(c(1, 0, 1, 0, 1, 0), c(360L, 40L, 50L, 50L, 15L, 15L)))
    n <- length(right)
    p_h <- tapply(right, stratum, mean)
    n_h <- tapply(right, stratum, length)
    formula_sd <- sqrt(sum((n_h / n)^2 * p_h * (1 - p_h) / n_h))
    boot_sd <- stats::sd(colSums(w * right) / n)
    expect_lt(abs(boot_sd / formula_sd - 1), 0.1)
})

test_that("contrasts find a loss and call alike models equal", {
    s <- stand_in_evaluation()
    set.seed(2)
    res <- sbsr_bootstrap_contrasts(
        s$evaluation, s$pred, s$reference, s$stratum,
        n_resamples = 200L, embeddings = c("same", "twin", "worse")
    )
    row <- function(kind, label, pct) {
        res[res$kind == kind & res$contrast == label & res$percent == pct, ]
    }
    # every model shares each resample: alike predictions differ by zero
    x <- row("experiment2", "same - twin", 100L)
    expect_identical(c(x$points_lo, x$points_hi, x$both_lo, x$both_hi), rep(0, 4))
    expect_false(x$both_clear)
    y <- row("drop", "worse", 1L)
    expect_true(y$both_clear)
    f1 <- s$evaluation$macro_f1
    worse <- s$evaluation$percent == 1 & s$evaluation$method == "worse"
    expect_equal(
        y$estimate,
        f1[worse & s$evaluation$experiment == 1][1] -
            f1[worse & s$evaluation$experiment == 2][1]
    )
    expect_false(row("drop", "same", 1L)$both_clear)
    expect_equal(nrow(res), 3L * 2L + 3L * 2L)
    # the same seed gives the same table
    set.seed(2)
    again <- sbsr_bootstrap_contrasts(
        s$evaluation, s$pred, s$reference, s$stratum,
        n_resamples = 200L, embeddings = c("same", "twin", "worse")
    )
    expect_identical(again, res)
    # predictions that do not give the macro F1 of the summary stop the run
    s$evaluation$macro_f1[1] <- s$evaluation$macro_f1[1] + 0.01
    expect_error(
        sbsr_bootstrap_contrasts(
            s$evaluation, s$pred, s$reference, s$stratum,
            n_resamples = 10L, embeddings = "same"
        ),
        "differ from the summary"
    )
})

test_that("predictions are read in the order of the points", {
    s <- stand_in_evaluation()
    dir <- withr::local_tempdir()
    ids <- as.character(seq_along(s$reference))
    write_stand_in_predictions(s, dir, ids)
    pred <- sbsr_read_predictions(s$evaluation, dir, ids)
    expect_identical(unname(pred), unname(s$pred))
    expect_error(
        sbsr_read_predictions(s$evaluation, dir, rev(ids)),
        "order of the points"
    )
})
