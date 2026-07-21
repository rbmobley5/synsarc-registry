# Project Report: AI-Assisted Data Extraction for a Synovial Sarcoma Registry Prototype

## 1. Motivation

Clinical registries and biorepositories for rare pediatric cancers face a
structural problem: the patient populations are small, the data is scattered
across clinical notes, pathology reports, and genomic pipelines, and the
people running these registries are usually clinical or research staff, not
software engineers. A registry lead who can pull structured answers out of
that data quickly — without waiting on a data analyst or writing SQL by hand
every time a question comes up — is directly valuable to that kind of team.

This project was built to get hands-on experience with that exact workflow:
pulling clinical-genomic data into a structured local database, then using an
LLM to translate plain-English questions into queries against it. It uses
fully public data (no PHI, no institutional affiliation) so it could be built
and shared openly as a portfolio piece, but the pattern — API pull → local
relational store → natural-language query layer → basic analytical output —
is the same shape as real registry tooling.

## 2. Data and scope

**Source:** [cBioPortal](https://www.cbioportal.org) public REST API, TCGA
Sarcoma (PanCancer Atlas) study (`sarc_tcga_pan_can_atlas_2018`). No
authentication required.

**Filter:** synovial sarcoma cases, identified via agreement between two
independent clinical attributes — `CANCER_TYPE_DETAILED == "Synovial Sarcoma"`
and `ONCOTREE_CODE == "SYNS"` — as a basic internal consistency check rather
than trusting a single field.

**Resulting cohort:** 10 patients, out of 245 total sarcoma cases in the
study. This is a small number, and that's the point: synovial sarcoma is a
rare subtype even within an already-rare disease category, so a realistic
registry tool for this population has to be useful at n=10, not just at
n=10,000. Reporting results honestly at this scale (e.g., not overstating
statistical significance) is itself part of what the project demonstrates.

## 3. Architecture

Four components, each independently runnable:

1. **Data layer** (`R/01_fetch_clinical_data.R`) — pulls patient- and
   sample-level clinical data plus mutation calls via the cBioPortal REST
   API (`httr`/`jsonlite`), pivots the API's long-format response into a
   wide clinical table, filters to the target subtype, and writes it to
   CSV.
2. **Database layer** (`R/02_build_database.R`) — loads the cleaned data
   into a local SQLite database (`RSQLite`/`DBI`) with `patients` and
   `mutations` tables.
3. **AI-assisted extraction layer** (`R/03_nl_query.R`) — the core
   differentiator. A user asks a plain-English question; Claude (via the
   Anthropic API) is given the live database schema and translates the
   question into a single read-only SQL `SELECT`; the query runs against
   SQLite; the result is handed back to Claude to phrase as a plain-English
   answer. A safety guard rejects anything that isn't a read-only `SELECT`
   before it reaches the database.
4. **Analytical layer** (`R/04_survival_analysis.R`) — a Kaplan-Meier
   overall-survival curve comparing patients above vs. below the cohort's
   median mutation count, using `survival`/`survminer`.

Full technical details and setup instructions are in `README.md`; this
document focuses on results and what the process surfaced.

## 4. Results

| Metric | Value |
|---|---|
| Cohort size | 10 |
| Living / deceased | 6 / 4 |
| Mutation count High/Low split cutoff (median) | 24 |
| Median overall survival, female patients | ~35.5 months |
| Mean age at diagnosis, high mutation-burden group | 48 years |
| Log-rank p-value, OS by mutation burden | 0.077 |

The Kaplan-Meier curve shows visible separation — the high mutation-burden
group's survival probability declines earlier and further than the
low-burden group — but at n=10 this doesn't clear the conventional p<0.05
threshold. That's reported as-is rather than rounded up to "significant,"
which matters more in a clinical context than in most other data work.

### Example natural-language queries and generated SQL

```
Q: What's the average age at diagnosis for patients with high mutation burden?
SQL: SELECT AVG(AGE) AS avg_age_high_mutation_burden
     FROM patients
     WHERE MUTATION_COUNT > (
         SELECT MEDIAN(MUTATION_COUNT) FROM patients WHERE MUTATION_COUNT IS NOT NULL
     ) AND AGE IS NOT NULL;
Answer: 48 years.

Q: How many patients are alive versus deceased?
SQL: SELECT OS_STATUS, COUNT(*) AS patient_count FROM patients
     WHERE OS_STATUS IS NOT NULL GROUP BY OS_STATUS;
Answer: 6 living, 4 deceased.

Q: What is the median overall survival in months for female patients?
SQL: SELECT AVG(OS_MONTHS) AS median_os_months FROM (
         SELECT OS_MONTHS FROM patients
         WHERE SEX = 'Female' AND OS_MONTHS IS NOT NULL
         ORDER BY OS_MONTHS
         LIMIT 2 - (SELECT COUNT(*) FROM patients WHERE SEX='Female' AND OS_MONTHS IS NOT NULL) % 2
         OFFSET (SELECT (COUNT(*)-1)/2 FROM patients WHERE SEX='Female' AND OS_MONTHS IS NOT NULL)
     );
Answer: ~35.47 months.
```

Every generated query is printed alongside its answer — not hidden — which
is a deliberate design choice: in a clinical data context, an
auditable "here's exactly what was run" trail matters more than a clean
chat-style answer on its own.

## 5. What building this surfaced (process notes)

A few things came up during development that are worth being able to speak
to directly, since they reflect real judgment calls rather than a pipeline
that worked perfectly on the first try:

- **Schema assumptions need verification, not memorization.** The first
  build assumed cBioPortal's clinical attribute names based on general
  familiarity with TCGA data (`CANCER_TYPE_DETAILED`, `OS_STATUS`, etc.).
  Rather than hardcoding those blindly, the fetch script pulls the actual
  attribute list at runtime and fails loudly with the real column names
  printed if the expected filter fields aren't present — so a future
  cBioPortal schema change breaks visibly instead of silently returning
  zero rows.
- **API request bodies need to match the exact endpoint contract.** The
  first attempt at pulling mutation data failed with a 400 error because
  the request body nested a `molecularProfileId` inside each sample
  identifier — redundant, since the profile ID was already in the URL path,
  and it didn't match the endpoint's actual expected schema. Fixed by
  sending a plain `sampleIds` list, which matches the API's `MutationFilter`
  contract.
- **LLM-generated SQL needs a persistent audit trail, not just spot-checking.**
  One generated query used SQLite's `MEDIAN()` aggregate (a real, supported
  function in RSQLite's bundled SQLite build, despite not being part of
  standard ANSI SQL) — this is exactly the kind of dialect-specific detail
  that's easy to get wrong when assuming portability across SQL engines, and
  printing the SQL made it easy to check rather than trust blindly.

## 6. Relevance to the target role

The CHOP posting for the synovial sarcoma registry/biorepository role lists,
as a desirable qualification, "experience in the use of new technologies
(including AI) and data tools to accelerate data extraction and
integration." This project is a direct, hands-on exercise in that specific
skill: pulling heterogeneous clinical-genomic data into a queryable
structure, then using an LLM to make that data accessible via natural
language rather than requiring manual SQL for every question — while
keeping the process auditable, which matters in any clinical data setting.

It does not substitute for institutional registry experience, REDCap/OnCore
familiarity, or IRB-governed data handling — those are genuinely different
skills this project doesn't touch. What it does demonstrate is the ability
to pick up an unfamiliar public API, build a working structured pipeline
around it, integrate an LLM responsibly (with guardrails against destructive
queries and a transparent audit trail), and honestly report both what worked
and what initially didn't.

## 7. Possible extensions (not built, but natural next steps)

- Multi-turn conversational refinement (e.g., "now filter to just deceased
  patients" as a follow-up, without restating the full question)
- A stricter pre-execution SQL validation step (e.g., `EXPLAIN QUERY PLAN`
  dry-run) to catch malformed or nonsensical generated queries before they
  run
- Extending the mutation data into the query layer (e.g., "which patients
  have mutations in TP53?")
- A lightweight Shiny or web front-end in place of the CLI, for a
  non-technical registry user
