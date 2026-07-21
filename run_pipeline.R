#!/usr/bin/env Rscript
# ============================================================================
# run_pipeline.R -- top-level orchestrator
#
# Runs the full pipeline in order:
#   1. Fetch clinical + mutation data from cBioPortal (synovial sarcoma cases)
#   2. Build the local SQLite registry database
#   3. Run a few example natural-language queries via the Claude API
#   4. Generate the Kaplan-Meier survival plot
#
# Requires: ANTHROPIC_API_KEY set in the environment (for step 3)
#           Internet access to cbioportal.org (for step 1)
# ============================================================================

# Run this script from the project root, e.g.:
#   cd synsarc-registry-demo && Rscript run_pipeline.R

message("\n=== STEP 1/4: Fetching clinical data from cBioPortal ===\n")
source("R/01_fetch_clinical_data.R")

message("\n=== STEP 2/4: Building SQLite registry database ===\n")
source("R/02_build_database.R")

message("\n=== STEP 3/4: Example natural-language queries ===\n")
source("R/03_nl_query.R")  # defines ask_registry() without launching the CLI (sourced, not run directly)

example_questions <- c(
  "What's the average age at diagnosis for patients with high mutation burden (top half of the cohort)?",
  "How many patients are alive versus deceased?",
  "What is the median overall survival in months for female patients?"
)

if (nchar(Sys.getenv("ANTHROPIC_API_KEY")) == 0) {
  message("ANTHROPIC_API_KEY not set -- skipping live NL query demo.")
  message("Set it with: Sys.setenv(ANTHROPIC_API_KEY='sk-ant-...') or export it in your shell.")
} else {
  for (q in example_questions) {
    result <- tryCatch(ask_registry(q), error = function(e) {
      message("Query failed: ", conditionMessage(e)); NULL
    })
    cat("\n")
  }
}

message("\n=== STEP 4/4: Kaplan-Meier survival analysis ===\n")
source("R/04_survival_analysis.R")

message("\n=== Pipeline complete. See output/ for results. ===\n")
