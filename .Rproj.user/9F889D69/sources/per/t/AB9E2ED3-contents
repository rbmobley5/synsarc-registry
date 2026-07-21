#!/usr/bin/env Rscript
# ============================================================================
# 01_fetch_clinical_data.R
#
# Pulls clinical + mutation data for synovial sarcoma cases from the public
# cBioPortal REST API (no authentication required), using the TCGA Sarcoma
# (PanCancer Atlas) study.
#
# Study: sarc_tcga_pan_can_atlas_2018
# API base: https://www.cbioportal.org/api  (Swagger docs at /api/swagger-ui/index.html)
#
# Output:
#   data/clinical_raw_patient.csv   (long format, all patient-level attributes)
#   data/clinical_raw_sample.csv    (long format, all sample-level attributes)
#   data/clinical_wide.csv          (wide, synovial-sarcoma cases only)
#   data/mutations_synovial.csv     (mutation calls for those cases)
# ============================================================================

suppressPackageStartupMessages({
  library(httr)
  library(jsonlite)
  library(dplyr)
})

BASE_URL   <- "https://www.cbioportal.org/api"
STUDY_ID   <- "sarc_tcga_pan_can_atlas_2018"
DATA_DIR   <- "data"
dir.create(DATA_DIR, showWarnings = FALSE)

# Filter used to identify synovial sarcoma cases within the broader sarcoma
# cohort. cBioPortal typically encodes this in CANCER_TYPE_DETAILED as
# "Synovial Sarcoma" and/or ONCOTREE_CODE as "SYNS". We check both and print
# what we actually found, so a stale assumption fails loudly instead of
# silently returning zero rows.
SUBTYPE_MATCH_FIELDS <- c("CANCER_TYPE_DETAILED", "ONCOTREE_CODE", "SUBTYPE")
SUBTYPE_MATCH_VALUES <- c("Synovial Sarcoma", "SYNS")

api_get <- function(path, query = list()) {
  url <- paste0(BASE_URL, path)
  resp <- GET(url, query = query, accept_json(),
              add_headers(`Accept` = "application/json"))
  if (status_code(resp) >= 400) {
    stop(sprintf("GET %s failed [%s]: %s", url, status_code(resp),
                 content(resp, "text", encoding = "UTF-8")))
  }
  fromJSON(content(resp, "text", encoding = "UTF-8"), flatten = TRUE)
}

api_post <- function(path, body, query = list()) {
  url <- paste0(BASE_URL, path)
  resp <- POST(url, query = query, body = toJSON(body, auto_unbox = TRUE),
               content_type_json(), accept_json())
  if (status_code(resp) >= 400) {
    stop(sprintf("POST %s failed [%s]: %s", url, status_code(resp),
                 content(resp, "text", encoding = "UTF-8")))
  }
  fromJSON(content(resp, "text", encoding = "UTF-8"), flatten = TRUE)
}

message("== 1. Confirming study exists: ", STUDY_ID, " ==")
study_info <- api_get(paste0("/studies/", STUDY_ID))
message("  Study name: ", study_info$name)
message("  Cancer type: ", study_info$cancerTypeId)

message("== 2. Pulling PATIENT-level clinical data (long format) ==")
clin_patient <- api_get(
  paste0("/studies/", STUDY_ID, "/clinical-data"),
  query = list(clinicalDataType = "PATIENT", projection = "SUMMARY",
               pageSize = 10000, pageNumber = 0)
)
write.csv(clin_patient, file.path(DATA_DIR, "clinical_raw_patient.csv"), row.names = FALSE)
message("  Patient-level rows: ", nrow(clin_patient))

message("== 3. Pulling SAMPLE-level clinical data (long format) ==")
clin_sample <- api_get(
  paste0("/studies/", STUDY_ID, "/clinical-data"),
  query = list(clinicalDataType = "SAMPLE", projection = "SUMMARY",
               pageSize = 10000, pageNumber = 0)
)
write.csv(clin_sample, file.path(DATA_DIR, "clinical_raw_sample.csv"), row.names = FALSE)
message("  Sample-level rows: ", nrow(clin_sample))

message("== 4. Pivoting to wide format and joining patient + sample data ==")
pivot_wide <- function(df, id_cols) {
  df %>%
    select(all_of(id_cols), clinicalAttributeId, value) %>%
    tidyr::pivot_wider(names_from = clinicalAttributeId, values_from = value,
                        values_fn = function(x) x[1])
}
patient_wide <- pivot_wide(clin_patient, "patientId")
# Sample-level rows carry both patientId and sampleId; keep both so sampleId
# survives the pivot (needed later for the mutations fetch).
sample_wide  <- pivot_wide(clin_sample, c("patientId", "sampleId"))

clinical_wide <- full_join(patient_wide, sample_wide, by = "patientId",
                            suffix = c("", "_sample"))

message("  Available clinical attribute columns:")
print(sort(colnames(clinical_wide)))

message("== 5. Filtering to synovial sarcoma cases ==")
match_field <- SUBTYPE_MATCH_FIELDS[SUBTYPE_MATCH_FIELDS %in% colnames(clinical_wide)]
if (length(match_field) == 0) {
  stop("None of the expected subtype columns (", paste(SUBTYPE_MATCH_FIELDS, collapse = ", "),
       ") were found. Inspect clinical_wide columns above and update SUBTYPE_MATCH_FIELDS.")
}

message("  Using match field(s): ", paste(match_field, collapse = ", "))
for (f in match_field) {
  message("  Unique values in ", f, ":")
  print(table(clinical_wide[[f]], useNA = "ifany"))
}

is_synovial <- Reduce(`|`, lapply(match_field, function(f) {
  clinical_wide[[f]] %in% SUBTYPE_MATCH_VALUES
}))
synovial <- clinical_wide[which(is_synovial), ]

if (nrow(synovial) == 0) {
  stop("No synovial sarcoma cases matched. Check the printed unique values above ",
       "and adjust SUBTYPE_MATCH_VALUES / SUBTYPE_MATCH_FIELDS accordingly.")
}
message("  Synovial sarcoma cases found: ", nrow(synovial))
write.csv(synovial, file.path(DATA_DIR, "clinical_wide.csv"), row.names = FALSE)

message("== 6. Pulling mutation data for these cases ==")
sample_ids <- unique(synovial$sampleId)
mol_profile_id <- paste0(STUDY_ID, "_mutations")

muts <- tryCatch({
  api_post(
    paste0("/molecular-profiles/", mol_profile_id, "/mutations/fetch"),
    # The molecularProfileId is already in the URL path, so the body is a
    # MutationFilter -- just a list of sample IDs (no nested profile id).
    body = list(sampleIds = as.list(sample_ids)),
    query = list(projection = "SUMMARY")
  )
}, error = function(e) {
  message("  Mutation fetch failed: ", conditionMessage(e))
  message("  (Continuing without mutation-level detail; MUTATION_COUNT from ",
          "clinical data is still available.)")
  NULL
})

if (!is.null(muts) && nrow(muts) > 0) {
  write.csv(muts, file.path(DATA_DIR, "mutations_synovial.csv"), row.names = FALSE)
  message("  Mutation rows: ", nrow(muts))
} else {
  message("  No mutation-level rows retrieved.")
}

message("== Done. Files written to ", DATA_DIR, "/ ==")
