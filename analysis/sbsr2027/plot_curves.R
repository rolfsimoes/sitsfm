# Figure of the SBSR 2027 paper: learning curves of the two experiments
#
# sbsr_curve_read() and the other functions come from pkgload::load_all()
#
# Folder of the results
#
results_dir <- "./data/results/sbsr2027"
dir.create(results_dir, recursive = TRUE, showWarnings = FALSE)
#
# 1. Read the evaluation summary that score_models.R wrote
#
evaluation <- sbsr_curve_read(file.path(results_dir, "accuracy_evaluation_2018.csv"))
#
# 2. Average the macro F1 over the rounds
#
curves <- sbsr_curve_summary(evaluation, column = "macro_f1")
#
# 3. Draw the figure and save it, 160 mm wide at 600 dpi, under a temporary
#    name renamed at the end, so a stopped run leaves no partial figure
#
figure <- sbsr_curve_plot(curves, ylab = "Macro F1")
png_file <- file.path(results_dir, "learning_curves.png")
ggplot2::ggsave(
    filename = paste0(png_file, ".tmp"),
    plot = figure,
    device = "png",
    width = 160,
    height = 85,
    units = "mm",
    dpi = 600
)
if (!file.rename(paste0(png_file, ".tmp"), png_file)) {
    stop("could not rename the figure to ", png_file, call. = FALSE)
}
