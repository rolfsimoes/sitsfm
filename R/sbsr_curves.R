# Training samples at each percent of the pool, the same in both experiments
.sbsr_sample_sizes <- c(
    `1` = 735, `5` = 3651, `10` = 7305, `15` = 10959, `20` = 14616,
    `25` = 18270, `50` = 36544, `75` = 54817, `100` = 73095
)
.sbsr_method_names <- c(
    btwins = "Barlow Twins", vicreg = "VICReg", lejepa = "LeJEPA",
    ts_mlp6 = "MLP (6 bands)", ts_tempcnn6 = "TempCNN (6 bands)",
    ae_centre_y = "AlphaEarth", tessera_unit_y = "TESSERA"
)
# The shapes tell apart colours that are close for colour blindness
.sbsr_method_colors <- stats::setNames(
    c("#2a78d6", "#eb6834", "#1baf7a", "#a3366a", "#4a3aa7", "#eda100", "#008300"),
    .sbsr_method_names
)
.sbsr_method_shapes <- stats::setNames(c(16, 17, 15, 5, 6, 18, 3), .sbsr_method_names)
.sbsr_experiment_names <- c(
    `1` = "(a) Experiment 1: pool with 2018",
    `2` = "(b) Experiment 2: pool without 2018"
)

#' @title Read the evaluation summary
#' @name sbsr_curve_read
#' @description Reads `accuracy_evaluation_2018.csv` as `score_models.R` writes it.
#' @param file Path of the summary.
#' @return A data frame with one row per model.
sbsr_curve_read <- function(file) {
    if (!file.exists(file)) {
        stop("no summary at ", file, "; run analysis/sbsr2027/score_models.R first")
    }
    rows <- utils::read.csv(file)
    needed <- c("experiment", "round", "percent", "method", "macro_f1")
    missing <- setdiff(needed, names(rows))
    if (length(missing)) {
        stop("the summary lacks the columns ", paste(missing, collapse = ", "))
    }
    rows
}

#' @title Points of the learning curves
#' @name sbsr_curve_summary
#' @description Mean and standard deviation over the rounds, per experiment,
#' method and fraction.
#' @param rows Evaluation summary with one row per model.
#' @param column Column with the metric.
#' @return A data frame with `experiment`, `method`, `percent`, `n_train`,
#' `mean`, `sd` and `n_rounds`.
sbsr_curve_summary <- function(rows, column = "macro_f1") {
    keys <- rows[c("experiment", "round", "percent", "method")]
    if (anyDuplicated(keys)) {
        stop("more than one row for a model")
    }
    rows$value <- rows[[column]]
    groups <- split(rows, rows[c("experiment", "method", "percent")], drop = TRUE)
    out <- lapply(groups, function(x) {
        data.frame(
            x[1, c("experiment", "method", "percent")],
            n_train = unname(.sbsr_sample_sizes[as.character(x$percent[[1]])]),
            mean = mean(x$value), sd = stats::sd(x$value), n_rounds = nrow(x)
        )
    })
    out <- do.call(rbind, unname(out))
    rownames(out) <- NULL
    out
}

#' @title Figure of the learning curves
#' @name sbsr_curve_plot
#' @description Panel (a) is experiment 1 and panel (b) is experiment 2. The
#' line is the mean over the rounds and the band one standard deviation.
#' @param summary Result of `sbsr_curve_summary()`.
#' @param ylab Label of the vertical axis.
#' @return A ggplot object, sized for a figure 160 mm wide.
sbsr_curve_plot <- function(summary, ylab = "Macro F1") {
    summary$method <- factor(.sbsr_method_names[summary$method], levels = .sbsr_method_names)
    summary$panel <- factor(
        .sbsr_experiment_names[as.character(summary$experiment)],
        levels = .sbsr_experiment_names
    )
    tick_labels <- paste0(names(.sbsr_sample_sizes), "%")
    # at 160 mm the labels of 20 and 75% overlap their neighbours
    tick_labels[names(.sbsr_sample_sizes) %in% c("20", "75")] <- ""
    ggplot2::ggplot(summary, ggplot2::aes(
        n_train, mean,
        colour = method, fill = method, shape = method, group = method
    )) +
        ggplot2::geom_ribbon(
            ggplot2::aes(ymin = mean - sd, ymax = mean + sd),
            alpha = 0.15, colour = NA
        ) +
        ggplot2::geom_line(linewidth = 0.5) +
        ggplot2::geom_point(size = 1.6) +
        ggplot2::facet_wrap(ggplot2::vars(panel)) +
        ggplot2::scale_x_log10(breaks = unname(.sbsr_sample_sizes), labels = tick_labels) +
        ggplot2::scale_y_continuous(labels = scales::label_number(accuracy = 0.01)) +
        ggplot2::scale_colour_manual(values = .sbsr_method_colors, drop = FALSE) +
        ggplot2::scale_fill_manual(values = .sbsr_method_colors, drop = FALSE) +
        ggplot2::scale_shape_manual(values = .sbsr_method_shapes, drop = FALSE) +
        ggplot2::labs(x = "Fraction of the training pool (log scale)", y = ylab) +
        ggplot2::theme_minimal(base_size = 10) +
        ggplot2::theme(
            legend.position = "top", legend.title = ggplot2::element_blank(),
            panel.grid.minor = ggplot2::element_blank(),
            strip.text = ggplot2::element_text(hjust = 0, face = "bold"),
            plot.background = ggplot2::element_rect(fill = "white", colour = NA)
        ) +
        ggplot2::theme(
            axis.text = ggplot2::element_text(size = ggplot2::rel(0.8 * 0.9)),
            axis.title = ggplot2::element_text(size = ggplot2::rel(0.75))
        )
}
