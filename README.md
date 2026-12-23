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

## SBSR 2027 experiments

`analysis/sbsr2027/experiments.R` runs the experiments of the SBSR 2027 paper on regional embeddings for the classification of the Cerrado in 2018. It compares seven methods: TempCNN and MLP on six Landsat bands, MLP on the Barlow Twins, VICReg and LeJEPA regional embeddings, and MLP on the AlphaEarth and TESSERA vectors. Experiment 2 trains with the labelled samples of 2020, 2022 and 2024. Experiment 1 trains with samples of 2018, 2020, 2022 and 2024, drawn once with as many samples per class as experiment 2. Each experiment runs 10 rounds of random draws at fractions from 1% to 100% of the training set.

The script reads from Hugging Face the labelled samples, the evaluation points of 2018 and their AlphaEarth and TESSERA vectors (dataset `rolfsimoes/samples-cerrado-sbsr2027`), and the regional encoders (model `e-sensing/encoders_cerrado`). It writes `pool.csv`, `draws.csv`, `predictions.csv` and `accuracy.csv` (accuracy and macro F1 of each model) to `data/results/sbsr2027`. The draws, predictions and scores are rewritten at the end of each round, so a stopped run keeps the finished rounds. The paper used revision `fbcea998a4173854a6a7d7cbd3bbeae4496de0c5` of `e-sensing/encoders_cerrado`; the script reads the current files of that repository.

Run it from the root of the repository:

```
Rscript analysis/sbsr2027/experiments.R
```

A full run trains 1,260 models in one process and takes several days on one GPU. The MLP methods give the same models when run again on the same GPU; on the CPU the same seeds give other models. TempCNN does not repeat exactly even on a GPU: two trainings of the same model differed by up to 0.68 percentage points of macro F1.
