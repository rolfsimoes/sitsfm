## sitsfm Package

**Scripts for testing foundational models in SITS**

This package contains scripts for running foundational models using the `sits` package. For more details, please refer to the section on embeddings in the 
[on-line book about `sits`](https://e-sensing.github.io/sitsbook/).

## Content of the scripts 

The scripts can be found in the `analysis` directory. All data necessary 
to run them in on Hugging Face. The results of each step are also available
in Hugging Face. 

1. `generate_ssl_encoders.R`: reads a set of samples and produces 
foundational models for the MAE, LeJEPA, VICReg, and Barlow Twins encoders
using self-supervised learning.

2. `generate_embeddings_cube_2018.R`: takes a two year Landsat-8 data cube
covering the Cerrado biome in Brazil from `2017-01-01` to `2018-12-31`
and generates embeddings cubes using
the MAE, LeJEPA, VICReg, and Barlow Twins encoders produced in step 1. 

3. `generate_embeddings_cube_2024.R`: takes a two year Landsat-8 data cube
covering the Cerrado biome in Brazil from `2023-01-01` to `2024-12-31`
and generates embeddings cubes using
the MAE, LeJEPA, VICReg, and Barlow Twins encoders produced in step 1.

4. `create_validation_points.R`: uses the result of classifications
produced using time series algorithms on data cubes (no embeddings)
combining agricultural classes produced by analysis using Sentinel-2 images
with natural cover classes using Landsat-8 from the period 2018 to 2024.
The resulting validation points are an approximation to a validation data
set that is used to assess the accuracy of the classification of the
embeddings cube.

5. `classify_vicreg_cube.R`: example of classification of an embeddings cube
using a set of labelled training samples and validated with the data set
produced in step 4. These data sets are independent. 

6. `accuracy_alpha_earth_2018.R`: use the validation points produced in 
step 4 to measure the accuracy of the classification of the Alpha Earth
embeddings for year 2018. This classification has been done using the
same set of labelled samples used in step 5. 

## Experiments of the SBSR 2027 paper

The scripts are in `analysis/sbsr2027` and write their results in `data/results/sbsr2027`. They use the functions of this package, which need `sits` 2.0.0 or later. Install the package with `devtools::install_github("e-sensing/sitsfm")`. The paper compares regional embeddings with global embeddings and time-series classifiers on nested fractions of a labelled pool, in ten rounds: experiment 1 trains with a pool that includes 2018, and experiment 2 with a pool that leaves it out.

7. `sbsr2027/draw_samples.R`: reads the labelled samples from Hugging Face and draws the pool of experiment 1 and the nested training fractions of each round of each experiment, into `draws/`. Every draw is a call of `sits_sample()` with a seed: each round has its own seed, and with the same seed the samples of a fraction are among those of a larger one. This needs a `sits` whose `sits_sample()` shuffles each whole class. The same draws come out on every run, as long as the class names sort the same way in the locale of the session. A new run overwrites the files with the same content. It needs enough memory for all the labelled samples.

8. `sbsr2027/plot_curves.R`: reads the evaluation summary in `inst/extdata/sbsr2027` and draws the figure of the paper, `learning_curves.png`.

9. `sbsr2027/bootstrap_points.R`: reads the evaluation summary, the evaluation points (`evaluation_2018_points.csv`) and the class each model predicted for each point (`predictions/`), and writes `bootstrap_contrasts.csv`: the 95% intervals of the drop of each method from experiment 1 to experiment 2 and of each pair of embeddings in experiment 2, per fraction. It resamples the evaluation points within their strata and the ten rounds, 2,000 times, with a fixed seed. The predictions must give the macro F1 of the summary, or the script stops. The intervals do not hold errors in the labels of the points, and there is no correction for the number of comparisons.
