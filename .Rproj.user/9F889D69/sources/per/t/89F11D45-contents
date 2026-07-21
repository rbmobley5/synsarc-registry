#!/usr/bin/env Rscript
# ============================================================================
# 04_survival_analysis.R
#
# Kaplan-Meier overall-survival curve for the synovial sarcoma cohort,
# stratified by tumor mutational burden (above vs. below cohort median
# MUTATION_COUNT). This is the "clinical/analytical layer" -- a quick
# visual sanity check of the kind a registry lead would want on hand.
#
# Output: output/km_survival_by_mutation_burden.png
# ============================================================================

suppressPackageStartupMessages({
  library(DBI)
  library(RSQLite)
  library(survival)
  library(survminer)
})

DB_PATH  <- "data/synovial_sarcoma_registry.sqlite"
OUT_DIR  <- "output"
dir.create(OUT_DIR, showWarnings = FALSE)

if (!file.exists(DB_PATH)) {
  stop("Database not found at ", DB_PATH, ". Run 01_fetch_clinical_data.R ",
       "and 02_build_database.R first.")
}

con <- dbConnect(RSQLite::SQLite(), DB_PATH)
df <- dbGetQuery(con, "
  SELECT PATIENT_ID, OS_STATUS, OS_MONTHS, MUTATION_COUNT
  FROM patients
  WHERE OS_STATUS IS NOT NULL AND OS_MONTHS IS NOT NULL AND MUTATION_COUNT IS NOT NULL
")
dbDisconnect(con)

if (nrow(df) < 4) {
  stop("Not enough complete cases (need OS_STATUS, OS_MONTHS, MUTATION_COUNT) ",
       "to fit a survival curve. Found ", nrow(df), " rows.")
}

# cBioPortal encodes OS_STATUS like "0:LIVING" / "1:DECEASED".
df$event <- as.integer(grepl("^1", df$OS_STATUS))

med_mut <- median(df$MUTATION_COUNT, na.rm = TRUE)
df$mutation_burden <- ifelse(df$MUTATION_COUNT > med_mut, "High", "Low")

message("Median MUTATION_COUNT used as cutoff: ", med_mut)
message("Group sizes:")
print(table(df$mutation_burden))

fit <- survfit(Surv(OS_MONTHS, event) ~ mutation_burden, data = df)

p <- ggsurvplot(
  fit,
  data = df,
  pval = TRUE,
  risk.table = TRUE,
  conf.int = FALSE,
  xlab = "Months",
  ylab = "Overall survival probability",
  title = "Synovial Sarcoma: Overall Survival by Mutation Burden",
  legend.title = "Mutation burden",
  legend.labs = sort(unique(df$mutation_burden)),
  palette = c("#2C7FB8", "#D95F02")
)

out_path <- file.path(OUT_DIR, "km_survival_by_mutation_burden.png")
png(out_path, width = 1400, height = 1000, res = 150)
print(p)
dev.off()

message("Survival plot written to: ", out_path)
