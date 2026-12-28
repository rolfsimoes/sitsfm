## sitsfm Package

**Scripts for testing foundational models in SITS**

This package contains scripts for running foundational models using the `sits` package. For more details, please refer to the section on embeddings in the 
[on-line book about `sits`](https://e-sensing.github.io/sitsbook/).

## SBSR 2027 experiments

The scripts in `analysis/sbsr2027` run the experiments of the SBSR 2027 paper on regional embeddings for the classification of the Cerrado in 2018. They read the labelled samples, the 2018 validation points and their AlphaEarth and TESSERA vectors from the Hugging Face dataset `e-sensing/samples-cerrado-sbsr2027`, and the regional encoders from the Hugging Face model `e-sensing/encoders-cerrado-sbsr2027`. They write their results to `data/results/sbsr2027`.

1. `draw_samples.R`: draws the training sets of experiment 1 (samples of 2018, 2020, 2022 and 2024, with as many samples per class as experiment 2) and experiment 2 (samples of 2020, 2022 and 2024), and the samples of each fraction from 1% to 100% in 30 rounds. Reads the labelled samples; writes `pool.csv` and `draws.csv`.
2. `classify_landsat_series.R`: trains TempCNN and MLP on the 6 Landsat bands for each experiment, round and fraction, and classifies the validation points. Reads `draws.csv`, the labelled samples and the validation points; writes `predictions_landsat_series.csv`.
3. `classify_ssl_embeddings.R`: trains MLP on the embeddings of the Barlow Twins, VICReg and LeJEPA encoders, and classifies the validation points. Reads `draws.csv`, the labelled samples, the validation points and the encoders; writes `predictions_ssl_embeddings.csv`.
4. `classify_global_embeddings.R`: trains MLP on the AlphaEarth and TESSERA vectors, and classifies the validation points. Reads `draws.csv` and the vectors of the labelled samples and of the validation points; writes `predictions_global_embeddings.csv`.
5. `measure_accuracy.R`: measures the accuracy and macro F1 of every model, and their mean and standard deviation over the rounds for each experiment, percent and method. Reads the `predictions_*.csv` files and the validation points; writes `accuracy.csv` and `accuracy_averages.csv`, from which Table 1 and Figure 1 are drawn.

Run the scripts in this order from the root of the repository:

```
Rscript analysis/sbsr2027/draw_samples.R
Rscript analysis/sbsr2027/classify_landsat_series.R
Rscript analysis/sbsr2027/classify_ssl_embeddings.R
Rscript analysis/sbsr2027/classify_global_embeddings.R
Rscript analysis/sbsr2027/measure_accuracy.R
```

The three encoders of the paper were pretrained by the three `pretrain_*.R` scripts, with batches of 128, and are published at revision `831da612c5d6e7a5adf4f930f81c88cbca425698` of `e-sensing/encoders-cerrado-sbsr2027`; the scripts read the current files of that repository.

The MLP methods give the same models when run again on the same GPU; on the CPU the same seeds give other models. TempCNN does not repeat exactly even on a GPU: two trainings of the same model differed by up to 0.68 percentage points of macro F1. A full run takes several days on one GPU.
