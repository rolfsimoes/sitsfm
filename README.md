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

5. `classify_vicreg_cube_2018.R`: example of classification of an embeddings cube
using a set of labelled training samples and validated with the data set
produced in step 4. These data sets are independent. 

6. `accuracy_alpha_earth_2018.R`: use the validation points produced in 
step 4 to measure the accuracy of the classification of the Alpha Earth
embeddings for year 2018. This classification has been done using the
same set of labelled samples used in step 5. 

## Experiments of the SBSR 2027 paper

This repository is used from a clone, not installed: an installed package would leave out the scripts, the tests and the data. The scripts are in `analysis/sbsr2027` and write their results in `data/results/sbsr2027`. The scripts read the data of the paper from one Hugging Face dataset, `<hf_owner>/samples-cerrado-sbsr2027`, with the labelled samples, the AlphaEarth and TESSERA vectors of the labelled samples and the pretraining series in `train/` and `pretrain/` and the evaluation points in `evaluation/`. The encoders and the models are in the model repository `<hf_owner>/models-cerrado-sbsr2027`, which has the layout of the folders `encoders/` and `models/` of `data/results/sbsr2027/` and a `descriptor/files.csv` that lists its files in the column `file`. Both names are built from `hf_owner`, set only in `analysis/sbsr2027/dataset.R` (`rolfsimoes` now; it changes to `e-sensing` after the transfer); the scripts source that file from the root folder. `train_models.R` and `evaluate_models.R` download an encoder, and `evaluate_models.R` the models, that the local folder lacks, so a reader can skip the pretraining and the training; a repository that is private needs the access token in `HF_TOKEN`. Open R at the root folder of the clone, load the package with `pkgload::load_all()` and run a script with `source("analysis/sbsr2027/draw_samples.R")`. The scripts need `sits` 2.0.0 with the internal function `.torch_threads_settable`; `draw_samples.R`, `pretrain_encoders.R`, `train_models.R` and `evaluate_models.R` stop without it. `testthat::test_local()` runs the tests; `tests/testthat/test-reproducibility.R` checks that the same seed gives the same result, with two seeds, each run twice. Its training test needs a GPU and is skipped without one; TempCNN does not repeat exactly on the GPU, so it passes within a tolerance that the test prints with the difference it measured. The tests use `inst/extdata/sbsr2027/test_samples.rds`: 308 of the labelled samples, 7 of each class in each label year, with their row in the labelled samples (`id`); `data-raw/test_samples.R` makes it, with seed 27072017, and needs memory for all the labelled samples. The paper compares regional embeddings with global embeddings and time-series classifiers on nested fractions of a labelled pool, in ten rounds: experiment 1 trains with a pool that includes 2018, and experiment 2 with a pool that leaves it out.

7. `sbsr2027/draw_samples.R`: reads the labelled samples from Hugging Face and draws the pool of experiment 1 and the nested training fractions of each round of each experiment, into `draws/`. Every draw is a call of `sits_sample()` with a seed: the seeds of the ten rounds are `sample.int(100000, 10)` after `set.seed(27072017)`, the pool takes 27072017 itself, and with the same seed the samples of a fraction are among those of a larger one. The seed of the paper is 27072017: 27 Jul 2017 as day, month and year, the first commit of the history of sits that continues today. This needs a `sits` whose `sits_sample()` shuffles each whole class. The same draws come out on every run, as long as the class names sort the same way in the locale of the session. A new run overwrites the files with the same content. It needs enough memory for all the labelled samples.

8. `sbsr2027/pretrain_encoders.R`: reads the pretraining set (`pretrain/cerrado-pretrain-2017-2024.parquet` of the dataset) from Hugging Face, stops unless it has the 647,967 series of the paper, and pretrains the Barlow Twins, VICReg and LeJEPA encoders on the 6 bands, with the seed 27072017 and 150 epochs, into `encoders/` (`ssl_<method>_tcnn_model_2017_2024.rds`), each with its metadata in a `json` file that names the md5 of the encoder. A run started again pretrains only the encoders that are not done: an encoder is done when its metadata name the seed and the md5 of the saved file; when all are done it reads no samples. It needs a GPU for the encoders to be those of the paper, and `sbsr2027/repeat_pretraining.R` checks first if a pretraining repeats on the GPU: for each method and the seeds 27072017 and 1022017 it pretrains on the first 12,288 series for 2 epochs, encodes the first 500 series and writes the embeddings to `repeat/embeddings_<method>_<seed>.csv`, so the md5 of the files of two runs can be compared; it stops when `torch` sees no GPU.

9. `sbsr2027/train_models.R`: reads the labelled samples from Hugging Face and the draws of `draw_samples.R` (`draws/`), and trains the 1,260 models of the paper (2 experiments, 10 rounds, 9 fractions, 7 methods) into `models/`, each with its metadata in a `json` file. The encoders come from `encoders/`, where `pretrain_encoders.R` wrote them; an encoder that is not there is downloaded from the model repository, and the run stops if the download of the encoder or of its metadata fails, or if the md5 of the file is not the one in its metadata, and then neither file is kept. The json of a model of an encoder names the md5 of its encoder, so a model trained on another encoder is trained again. The AlphaEarth and TESSERA embeddings of the samples come from the dataset. Every model of a round, at any fraction, method and experiment, trains with the seed of its round, computed as in `draw_samples.R`. A run started again trains only the models that are not done; a model is done when its metadata name the md5 of its current draw file, the seed, the seed of its round and the md5 of the saved model. The models reproduce only on a GPU: `sits` trains on the GPU when `torch` sees one, and the MLP trained on the CPU does not give the same models. It needs a `sits` whose `sits_mlp()` and `sits_tempcnn()` take a `seed`, and enough memory for all the labelled samples. The script trains one model at a time; the models of the delivered paper were trained several at a time on one GPU, with `sits` at commit `91effa80`; the models of the paper are trained again with this script and `sits` 2.0.0 with the internal function `.torch_threads_settable`. The log gives the time of each input and of each model. `sbsr2027/time_training.R` writes the draws and runs `train_models.R` at the fractions of 1% and 100% of round 1 only (28 models, written to `timing/` so the models of the paper are never touched), to time a round; it stops when `torch` sees no GPU.

10. `sbsr2027/evaluate_models.R`: reads the evaluation points of 2018 (the series and the AlphaEarth and TESSERA vectors) from Hugging Face and the encoders from `encoders/`, and lists the saved models (`models/`) from their `.json` files. If `models/` has no `.json` file, the metadata of every model come from the model repository (`descriptor/files.csv`): they are downloaded next to `models/` (in `models.download/`); when all have arrived the descriptor is saved in `models/files.csv` and the files are moved in. While that file is there, each run completes any metadata file that is missing (from `models.download/` or by a new download), or stops, so a move that was interrupted is finished by the next run. A model file or an encoder that the folder lacks is downloaded, and a model whose md5 is not the one in its metadata stops the run. A clean evaluation from the model repository makes 2,527 requests (1 descriptor, 1,260 metadata files, 1,260 models, 3 encoders with their metadata), one file each and with no retry: if one fails, the message gives the HTTP status, and a new run goes on from the files that arrived. Each download waits up to 600 s. Each model whose prediction is missing, or does not name the md5 of the model, predicts the points into `predictions/`, one file per model; a model trained again is predicted again, and the others are left as they are. It stops if a model to predict was trained on another encoder than the saved one. It only predicts; `score_models.R` scores.

11. `sbsr2027/score_models.R`: reads the evaluation points from the dataset on Hugging Face and the predictions of every model (`predictions/`), and stops if it has not the 1,260 models of the paper (`n_expected` in the script), if a prediction is not in the order of the points, if its model was trained again since, or if a saved model has no prediction. It writes `accuracy_evaluation_2018.csv` (per model: the points, the points right, the accuracy, and the macro and weighted F1; every point counts, the reference is the `label` of the published file) and `bootstrap_contrasts.csv`: the 95% intervals of the drop of each method from experiment 1 to experiment 2 and of each pair of embeddings in experiment 2, per fraction. It resamples the evaluation points within their strata and the ten rounds, 2,000 times, with a fixed seed. The intervals do not hold errors in the labels of the points, and there is no correction for the number of comparisons.

12. `sbsr2027/plot_curves.R`: reads `accuracy_evaluation_2018.csv` that `score_models.R` wrote in `data/results/sbsr2027` and draws the figure of the paper, `learning_curves.png`: the mean macro F1 over the rounds of each method against the fraction of the pool, experiment 1 in panel (a) and experiment 2 in panel (b), with a band of one standard deviation. It stops if the summary is not there. Load the package with `pkgload::load_all()` first.
