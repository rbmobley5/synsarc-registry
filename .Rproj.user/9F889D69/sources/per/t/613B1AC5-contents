#!/usr/bin/env Rscript
# ============================================================================
# 02_build_database.R
#
# Loads data/clinical_wide.csv (and mutations_synovial.csv, if present) into
# a local SQLite database, so the NL-to-SQL layer has something structured
# to query. This mirrors, at small scale, how a registry's clinical
# database would be organized.
#
# Output: data/synovial_sarcoma_registry.sqlite
#   tables: patients, mutations (if available)
# ============================================================================

suppressPackageStartupMessages({
  library(DBI)
  library(RSQLite)
  library(dplyr)
})

DATA_DIR <- "data"
DB_PATH  <- file.path(DATA_DIR, "synovial_sarcoma_registry.sqlite")

clin_path <- file.path(DATA_DIR, "clinical_wide.csv")
if (!file.exists(clin_path)) {
  stop("Missing ", clin_path, ". Run 01_fetch_clinical_data.R first.")
}
clinical <- read.csv(clin_path, stringsAsFactors = FALSE)

# --- Light cleaning -----------------------------------------------------
# Coerce commonly-numeric clinical fields if present; leave anything else
# as-is (the schema varies slightly by cBioPortal study/version).
numeric_candidates <- c("AGE", "OS_MONTHS", "DFS_MONTHS", "MUTATION_COUNT",
                         "FRACTION_GENOME_ALTERED")
for (col in intersect(numeric_candidates, colnames(clinical))) {
  clinical[[col]] <- suppressWarnings(as.numeric(clinical[[col]]))
}

# Standardize an id column name for convenience in SQL queries later.
if ("patientId" %in% colnames(clinical) && !"PATIENT_ID" %in% colnames(clinical)) {
  clinical$PATIENT_ID <- clinical$patientId
}

message("Clinical table: ", nrow(clinical), " rows x ", ncol(clinical), " columns")

if (file.exists(DB_PATH)) file.remove(DB_PATH)
con <- dbConnect(RSQLite::SQLite(), DB_PATH)

dbWriteTable(con, "patients", clinical, overwrite = TRUE)

muts_path <- file.path(DATA_DIR, "mutations_synovial.csv")
if (file.exists(muts_path)) {
  mutations <- read.csv(muts_path, stringsAsFactors = FALSE)
  dbWriteTable(con, "mutations", mutations, overwrite = TRUE)
  message("Mutations table: ", nrow(mutations), " rows x ", ncol(mutations), " columns")
} else {
  message("No mutations_synovial.csv found; skipping mutations table.")
}

message("\nTables in database:")
print(dbListTables(con))
message("\n'patients' schema:")
print(dbGetQuery(con, "PRAGMA table_info(patients)")[, c("name", "type")])

dbDisconnect(con)
message("\nDatabase written to: ", DB_PATH)
