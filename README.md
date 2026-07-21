# Synovial Sarcoma Registry Demo: AI-Assisted Data Extraction

A small, self-contained R project demonstrating a pattern relevant to clinical
registry/biorepository work: pulling public genomic-clinical data into a local
database, then using an LLM to accelerate ad-hoc data extraction via natural
language, with a basic survival analysis on top.

**Why this exists:** built as a hands-on learning project to explore clinical
database + AI-assisted extraction workflows -- specifically the kind of "use
new technologies (including AI) to accelerate data extraction and
integration" work called out in registry/biorepository job postings. It is
not affiliated with any institution or existing registry; it's a
self-directed exercise using fully public data.

## Data source

[cBioPortal](https://www.cbioportal.org) public REST API (no authentication
required) — **TCGA Sarcoma (PanCancer Atlas)** study
(`sarc_tcga_pan_can_atlas_2018`), filtered to the synovial sarcoma subtype.
Includes patient demographics, survival outcomes, and somatic mutation
counts/calls. Note that synovial sarcoma is a rare subtype even within this
already-rare sarcoma cohort, so the resulting N is small — a realistic
feature of rare-tumor registry work, not a bug in the pipeline.

## Architecture

```
cBioPortal REST API                                                                                    
     │  httr GET/POST (clinical-data, mutations/fetch)                                                  
     ▼                                                                                                   
R/01_fetch_clinical_data.R  ──► data/clinical_wide.csv, mutations_synovial.csv
     │                                                                                                   
     ▼                                                                                                   
R/02_build_database.R  ──► data/synovial_sarcoma_registry.sqlite  (patients, mutations tables)
     │                                                                                                   
     ├──► R/03_nl_query.R  ──► Claude API (NL question → SQL → run → NL answer)
     │
     └──► R/04_survival_analysis.R  ──► output/km_survival_by_mutation_burden.png
```

**The AI-assisted extraction layer (`R/03_nl_query.R`)** is the piece most
directly relevant to the "AI accelerating data extraction" skill:

1. The script introspects the live SQLite schema (so the prompt never goes
   stale relative to the actual table structure).
2. A user's plain-English question + the schema are sent to the Claude API,
   which returns a single SQL `SELECT` query.
3. A safety guard rejects anything that isn't a read-only `SELECT` before it
   touches the database (basic defense against prompt injection / accidental
   destructive queries).
4. The query runs against SQLite; the result rows go back to Claude, which
   phrases a plain-English answer.

This is deliberately simple (no vector DB, no agent framework) — the point is
to show the core mechanic clearly enough to discuss and extend in an
interview, not to over-engineer a portfolio piece.

## Setup

```r
# System dependencies (Ubuntu/Debian) -- installs R packages via apt so you
# don't need a CRAN mirror configured:
sudo apt-get install -y r-cran-httr r-cran-jsonlite r-cran-rsqlite \
  r-cran-dplyr r-cran-ggplot2 r-cran-survminer
```

Or, from within R, the equivalent CRAN installs:

```r
install.packages(c("httr", "jsonlite", "DBI", "RSQLite", "dplyr",
                    "ggplot2", "survminer", "survival"))
```

Set your Anthropic API key (needed only for the NL query layer):

```bash
export ANTHROPIC_API_KEY="sk-ant-..."
# or copy .Renviron.example to .Renviron and fill it in
```

## Running it

```bash
Rscript run_pipeline.R
```

or step by step:

```bash
Rscript R/01_fetch_clinical_data.R      # pulls + filters cBioPortal data
Rscript R/02_build_database.R           # builds the SQLite registry DB
Rscript R/03_nl_query.R                 # interactive NL query CLI
Rscript R/04_survival_analysis.R        # writes the KM plot
```

## Example natural-language queries

```r
source("R/03_nl_query.R")
ask_registry("What's the average age at diagnosis for patients with high mutation burden?")
ask_registry("How many patients are alive versus deceased?")
ask_registry("What is the median overall survival in months for female patients?")
```

Each call prints the generated SQL (for transparency/auditability — important
in a clinical context) alongside the plain-English answer.

## Output

`output/km_survival_by_mutation_burden.png` — Kaplan-Meier overall survival
curves comparing patients above vs. below the cohort median mutation count,
with an at-risk table and log-rank p-value.

### Actual results from this run

Pulling the live cBioPortal data for `sarc_tcga_pan_can_atlas_2018` and
filtering to `CANCER_TYPE_DETAILED == "Synovial Sarcoma"` /
`ONCOTREE_CODE == "SYNS"` (both agree) yields **10 synovial sarcoma cases**
out of 245 total sarcoma cases in the study — a useful reminder that rare
tumor subtypes mean small-N registries are the norm, not the exception, in
this kind of work.

| Metric | Value |
|---|---|
| Cohort size | 10 |
| Living / deceased | 6 / 4 |
| Median mutation count (High/Low split cutoff) | 24 |
| Median OS, female patients | ~35.5 months |
| Mean age, high mutation-burden group | 48 years |
| Log-rank p-value (High vs. Low mutation burden, OS) | 0.077 |

The KM curve shows a visible separation between high- and low-mutation-burden
groups (worse survival in the high-burden group), though at n=10 this isn't
statistically significant at the conventional 0.05 threshold — expected and
appropriately reported as such given the sample size, not overstated.

Example transcript of the NL query layer in action:

```
Q: What's the average age at diagnosis for patients with high mutation burden?
Generated SQL: SELECT AVG(AGE) AS avg_age_high_mutation_burden
FROM patients
WHERE MUTATION_COUNT > (SELECT MEDIAN(MUTATION_COUNT) FROM patients WHERE MUTATION_COUNT IS NOT NULL)
AND AGE IS NOT NULL;
Answer: The average age at diagnosis for patients with a high mutation burden
(above the median mutation count) is 48 years.
```

## Known limitations

- Column names are pulled dynamically from whatever cBioPortal returns for
  this study; if cBioPortal changes its schema, `01_fetch_clinical_data.R`
  will print the available columns and fail loudly rather than silently
  filtering to zero rows.
- Cohort size is small (rare tumor subtype), so statistical results here are
  illustrative, not clinically meaningful.
- The NL-to-SQL layer is a straightforward single-turn translation, not a
  multi-step agent. Ambiguous questions can produce SQL that answers a
  slightly different question than intended — the printed SQL makes that
  auditable rather than hidden.
