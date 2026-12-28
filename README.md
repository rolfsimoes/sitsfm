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

The scripts in `analysis/sbsr2027` run the experiments of the SBSR 2027 paper on regional embeddings for the classification of the Cerrado in 2018. They read the labelled samples, the 2018 evaluation points and their AlphaEarth and TESSERA vectors from the Hugging Face dataset `rolfsimoes/samples-cerrado-sbsr2027`, and the regional encoders from the Hugging Face model `rolfsimoes/encoders-cerrado-sbsr2027`. They write their results to `data/results/sbsr2027`.

1. `draw_samples.R`: draws the training sets of experiment 1 (samples of 2018, 2020, 2022 and 2024, with as many samples per class as experiment 2) and experiment 2 (samples of 2020, 2022 and 2024), and the samples of each fraction from 1% to 100% in 10 rounds. Reads the labelled samples; writes `pool.csv` and `draws.csv`.
2. `classify_landsat_series.R`: trains TempCNN and MLP on the 6 Landsat bands for each experiment, round and fraction, and classifies the evaluation points. Reads `draws.csv`, the labelled samples and the evaluation points; writes `predictions_landsat_series.csv`.
3. `classify_ssl_embeddings.R`: trains MLP on the embeddings of the Barlow Twins, VICReg and LeJEPA encoders, and classifies the evaluation points. Reads `draws.csv`, the labelled samples, the evaluation points and the encoders; writes `predictions_ssl_embeddings.csv`.
4. `classify_global_embeddings.R`: trains MLP on the AlphaEarth and TESSERA vectors, and classifies the evaluation points. Reads `draws.csv` and the vectors of the labelled samples and of the evaluation points; writes `predictions_global_embeddings.csv`.
5. `measure_accuracy.R`: measures the accuracy and macro F1 of every model, and their mean and standard deviation over the rounds for each experiment, percent and method. Reads the `predictions_*.csv` files and the evaluation points; writes `accuracy.csv` and `accuracy_averages.csv`, from which Table 1 and Figure 1 are drawn.

Run the scripts in this order from the root of the repository:

```
Rscript analysis/sbsr2027/draw_samples.R
Rscript analysis/sbsr2027/classify_landsat_series.R
Rscript analysis/sbsr2027/classify_ssl_embeddings.R
Rscript analysis/sbsr2027/classify_global_embeddings.R
Rscript analysis/sbsr2027/measure_accuracy.R
```

The three encoders of the paper were pretrained by the three `pretrain_*.R` scripts, with batches of 128, and are published at revision `831da612c5d6e7a5adf4f930f81c88cbca425698` of `rolfsimoes/encoders-cerrado-sbsr2027`; the scripts read the current files of that repository.

The MLP methods give the same models when run again on the same GPU; on the CPU the same seeds give other models. TempCNN does not repeat exactly even on a GPU: two trainings of the same model differed by up to 0.68 percentage points of macro F1. A full run takes several days on one GPU.
