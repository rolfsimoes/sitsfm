#
# Pretrain the LeJEPA encoder with the settings of the paper and a batch
# size of 128 on the samples of 2017 to 2024, and save it to a local file
#
library(sits)
#
# 1. Read the pretraining samples
#
pretrain_samples <- sits_from_hf(
    repo = "e-sensing/samples_cerrado",
    file = "samples_cerrado_2017_2024_pretrain.parquet",
    type = "dataset"
)
#
# 2. Pretrain the encoder with LeJEPA on a TempCNN
#
# the paper encoder (e-sensing/encoders_cerrado) with batch size 128, not 512
ssl_lejepa_model <- sits_pre_train(
    samples = pretrain_samples,
    rl_method = sits_ssl_lejepa(
        embedding_dim = 64,
        proj_dim = 128,
        lj_lambda = 0.02,
        num_knots = 17,
        num_slices = 256,
        encoder_model = sits_tempcnn(),
        epochs = 150,
        batch_size = 128,
        validation_split = 0.2,
        opt_hparams = list(
            lr = 5e-04,
            eps = 1e-08,
            weight_decay = 1e-06
        ),
        lr_decay_epochs = 1,
        lr_decay_rate = 0.95,
        patience = 20,
        min_delta = 0.01,
        verbose = TRUE,
        seed = 10
    )
)
#
# 3. Save the encoder in the working directory
#
saveRDS(ssl_lejepa_model, "ssl_lejepa_tcnn_model_2017_2024_batch128.rds")
