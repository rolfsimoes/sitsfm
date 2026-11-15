# Extracted from test-bootstrap.R:27

# test -------------------------------------------------------------------------
set.seed(1)
stratum <- rep(c("s1", "s2", "s3"), c(400L, 100L, 30L))
w <- sbsr_stratum_resamples(stratum, 3000L)
