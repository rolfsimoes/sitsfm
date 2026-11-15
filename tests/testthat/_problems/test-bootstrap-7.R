# Extracted from test-bootstrap.R:7

# test -------------------------------------------------------------------------
pred <- cbind(c("A", "A", "B", "B"), c("C", "A", "A", "A"))
reference <- c("A", "A", "A", "B")
got <- sbsr_macro_f1(pred, reference)
