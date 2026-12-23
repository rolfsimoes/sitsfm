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

# the summary as score_models.R writes it: no label_year, no stratified accuracy
write_stand_in_summary <- function(file) {
    rows <- expand.grid(
        experiment = 1:2, round = 1:3, percent = c(1L, 100L), method = c("btwins", "ae_centre_y"),
        stringsAsFactors = FALSE
    )
    rows$n_points <- 3093L
    rows$n_correct <- 2000L
    rows$accuracy <- rows$n_correct / rows$n_points
    # three rounds per cell, skewed, so a median differs from the mean
    rows$macro_f1 <- c(0.50, 0.52, 0.80)[rows$round] + 0.01 * rows$experiment +
        0.1 * (rows$percent == 100) + 0.02 * (rows$method == "ae_centre_y")
    rows$weighted_f1 <- rows$macro_f1 + 0.01
    utils::write.csv(rows, file, row.names = FALSE)
    rows
}

test_that("the curves are built from the summary of score_models.R", {
    file <- tempfile(fileext = ".csv")
    rows <- write_stand_in_summary(file)
    out <- sbsr_curve_summary(sbsr_curve_read(file))
    # 2 experiments x 2 methods x 2 fractions, each the mean of 3 rounds
    expect_equal(nrow(out), 8L)
    expect_equal(out$n_rounds, rep(3L, 8))
    one <- rows[rows$experiment == 2 & rows$method == "ae_centre_y" & rows$percent == 100, ]
    got <- out[out$experiment == 2 & out$method == "ae_centre_y" & out$percent == 100, ]
    expect_equal(got$mean, mean(one$macro_f1))
    expect_false(isTRUE(all.equal(got$mean, stats::median(one$macro_f1))))
    expect_equal(got$n_train, 73095)
})

test_that("a missing summary or a missing column stops the figure", {
    expect_error(sbsr_curve_read(tempfile(fileext = ".csv")), "score_models.R")
    file <- tempfile(fileext = ".csv")
    utils::write.csv(data.frame(experiment = 1, round = 1), file, row.names = FALSE)
    expect_error(sbsr_curve_read(file), "macro_f1")
})

test_that("plot_curves.R draws the figure from the summary in the results folder", {
    script <- normalizePath(test_path("..", "..", "analysis", "sbsr2027", "plot_curves.R"))
    withr::local_dir(withr::local_tempdir())
    dir.create("data/results/sbsr2027", recursive = TRUE)
    rows <- write_stand_in_summary("data/results/sbsr2027/accuracy_evaluation_2018.csv")
    # the names ggsave() writes to, recorded before the real call
    written <- character()
    real_ggsave <- ggplot2::ggsave
    local_mocked_bindings(
        ggsave = function(filename, ...) {
            written <<- c(written, filename)
            real_ggsave(filename, ...)
        },
        .package = "ggplot2"
    )
    ran <- new.env(parent = environment())
    sys.source(script, envir = ran)
    # the curves are those of the stand-in, not of another summary
    expect_equal(ran$curves, sbsr_curve_summary(rows))
    png_file <- "data/results/sbsr2027/learning_curves.png"
    expect_true(file.exists(png_file))
    expect_gt(file.size(png_file), 0)
    # written under a temporary name and renamed, so a stopped run leaves no partial figure
    expect_length(written, 1L)
    expect_false(basename(written) == basename(png_file))
    expect_false(file.exists(written))
    expect_identical(
        list.files(dirname(png_file), pattern = "^learning_curves"), basename(png_file)
    )
})
