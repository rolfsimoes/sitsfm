two_rounds <- data.frame(
    experiment = rep(1:2, each = 2), round = rep(1:2, 2), percent = 1L,
    method = "btwins", macro_f1 = c(0.70, 0.80, 0.60, 0.60)
)

test_that("a curve point is the mean and sd over rounds, with the pool size", {
    out <- sbsr_curve_summary(two_rounds)
    expect_equal(out$mean, c(0.75, 0.60))
    # sd of 0.70 and 0.80 is 0.1 / sqrt(2)
    expect_equal(out$sd, c(0.1 / sqrt(2), 0))
    expect_equal(out$n_train, c(735, 735))
    expect_equal(out$n_rounds, c(2L, 2L))
})

test_that("two rows of one model stop the summary", {
    expect_error(sbsr_curve_summary(rbind(two_rounds, two_rounds)), "more than one row")
})

test_that("the figure has two panels, no title, and hides two tick labels", {
    built <- ggplot2::ggplot_build(sbsr_curve_plot(sbsr_curve_summary(two_rounds)))
    expect_equal(nrow(built$layout$layout), 2L)
    expect_null(built$plot$labels$title)
    labels <- built$layout$panel_params[[1]]$x$get_labels()
    expect_equal(sum(labels == ""), 2L)
})
