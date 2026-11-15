# Figure of the SBSR 2027 paper: learning curves of the two experiments
#
library(sitsfm)
#
# Folder of the results
#
results_dir <- "./data/results/sbsr2027"
dir.create(results_dir, recursive = TRUE, showWarnings = FALSE)
#
# 1. Read the evaluation summary
#
evaluation <- utils::read.csv(
    system.file("extdata/sbsr2027/accuracy_evaluation_2018.csv", package = "sitsfm")
)
#
# 2. Average the macro F1 over the rounds
#
curves <- sbsr_curve_summary(evaluation, column = "macro_f1")
#
# 3. Draw the figure and save it, 160 mm wide at 600 dpi
#
figure <- sbsr_curve_plot(curves, ylab = "Macro F1")
ggplot2::ggsave(
    filename = file.path(results_dir, "learning_curves.png"),
    plot = figure,
    width = 160,
    height = 85,
    units = "mm",
    dpi = 600
)
