#!/usr/bin/env Rscript
# ============================================================================
# 03_nl_query.R
#
# Natural-language query interface over the synovial sarcoma registry
# SQLite database. This is the "AI accelerating data extraction" layer:
#
#   user question (plain English)
#         |
#         v
#   Claude API: translate to a read-only SQL query against our known schema
#         |
#         v
#   run query against SQLite
#         |
#         v
#   Claude API: turn the result rows back into a plain-English answer
#
# Requires: environment variable ANTHROPIC_API_KEY
#
# Usage (interactive):
#   Rscript R/03_nl_query.R
#
# Usage (from another script):
#   source("R/03_nl_query.R")
#   ask_registry("What's the average age at diagnosis for patients with high mutation burden?")
# ============================================================================

suppressPackageStartupMessages({
  library(httr)
  library(jsonlite)
  library(DBI)
  library(RSQLite)
})

DB_PATH <- "data/synovial_sarcoma_registry.sqlite"
CLAUDE_MODEL <- "claude-sonnet-4-6"
ANTHROPIC_API_URL <- "https://api.anthropic.com/v1/messages"

# ---------------------------------------------------------------------------
# Introspect the live DB schema so the prompt is always accurate, rather than
# hardcoding column names that may drift if the fetch script pulls a
# different attribute set.
# ---------------------------------------------------------------------------
get_schema_description <- function(con) {
  tables <- dbListTables(con)
  parts <- lapply(tables, function(tbl) {
    info <- dbGetQuery(con, sprintf("PRAGMA table_info(%s)", tbl))
    cols <- paste0("  - ", info$name, " (", info$type, ")", collapse = "\n")
    sample <- tryCatch(
      dbGetQuery(con, sprintf("SELECT * FROM %s LIMIT 2", tbl)),
      error = function(e) NULL
    )
    sprintf("Table `%s` columns:\n%s", tbl, cols)
  })
  paste(parts, collapse = "\n\n")
}

call_claude <- function(system_prompt, user_prompt, max_tokens = 1000) {
  api_key <- Sys.getenv("ANTHROPIC_API_KEY")
  if (nchar(api_key) == 0) {
    stop("ANTHROPIC_API_KEY environment variable is not set. ",
         "Set it with Sys.setenv(ANTHROPIC_API_KEY='sk-ant-...') or in your ",
         "shell before running this script.")
  }

  resp <- POST(
    ANTHROPIC_API_URL,
    add_headers(
      `x-api-key` = api_key,
      `anthropic-version` = "2023-06-01",
      `content-type` = "application/json"
    ),
    body = toJSON(list(
      model = CLAUDE_MODEL,
      max_tokens = max_tokens,
      system = system_prompt,
      messages = list(list(role = "user", content = user_prompt))
    ), auto_unbox = TRUE)
  )

  if (status_code(resp) >= 400) {
    stop("Claude API error [", status_code(resp), "]: ",
         content(resp, "text", encoding = "UTF-8"))
  }

  parsed <- fromJSON(content(resp, "text", encoding = "UTF-8"), simplifyVector = FALSE)
  text_blocks <- Filter(function(b) b$type == "text", parsed$content)
  paste(sapply(text_blocks, function(b) b$text), collapse = "\n")
}

# Guard against anything other than a read-only SELECT reaching the DB.
is_safe_select <- function(sql) {
  sql_clean <- trimws(sql)
  grepl("^SELECT", sql_clean, ignore.case = TRUE) &&
    !grepl("\\b(INSERT|UPDATE|DELETE|DROP|ALTER|ATTACH|PRAGMA|CREATE)\\b",
           sql_clean, ignore.case = TRUE)
}

nl_to_sql <- function(question, schema_desc) {
  system_prompt <- paste0(
    "You translate natural-language questions into a single read-only SQLite ",
    "SELECT query against the schema below. Respond with ONLY the SQL query ",
    "text -- no markdown fences, no explanation, no preamble.\n\n",
    "Schema:\n", schema_desc
  )
  sql <- call_claude(system_prompt, question, max_tokens = 400)
  sql <- gsub("```sql|```", "", sql)
  trimws(sql)
}

sql_result_to_answer <- function(question, sql, result_df) {
  result_json <- toJSON(result_df, auto_unbox = TRUE, na = "null")
  system_prompt <- paste(
    "You answer a user's question in one or two plain-English sentences,",
    "using only the query result data provided. Be precise with numbers.",
    "Do not mention SQL or databases in your answer."
  )
  user_prompt <- sprintf(
    "Question: %s\n\nSQL query used: %s\n\nQuery result (JSON): %s",
    question, sql, result_json
  )
  call_claude(system_prompt, user_prompt, max_tokens = 300)
}

ask_registry <- function(question, db_path = DB_PATH, verbose = TRUE) {
  con <- dbConnect(RSQLite::SQLite(), db_path)
  on.exit(dbDisconnect(con))

  schema_desc <- get_schema_description(con)
  sql <- nl_to_sql(question, schema_desc)

  if (verbose) {
    message("Q: ", question)
    message("Generated SQL: ", sql)
  }

  if (!is_safe_select(sql)) {
    stop("Refusing to execute non-SELECT or unsafe-looking SQL: ", sql)
  }

  result <- tryCatch(
    dbGetQuery(con, sql),
    error = function(e) stop("SQL execution failed: ", conditionMessage(e),
                             "\nGenerated SQL was: ", sql)
  )

  answer <- sql_result_to_answer(question, sql, result)

  if (verbose) {
    message("Result rows: ", nrow(result))
    message("Answer: ", answer)
  }

  invisible(list(question = question, sql = sql, result = result, answer = answer))
}

# ---------------------------------------------------------------------------
# Interactive CLI when run directly (not sourced)
# ---------------------------------------------------------------------------
if (sys.nframe() == 0) {
  if (!file.exists(DB_PATH)) {
    stop("Database not found at ", DB_PATH, ". Run 01_fetch_clinical_data.R ",
         "and 02_build_database.R first.")
  }
  cat("Synovial Sarcoma Registry -- Natural Language Query\n")
  cat("Type a question, or 'quit' to exit.\n\n")
  repeat {
    q <- readline("> ")
    if (tolower(trimws(q)) %in% c("quit", "exit", "")) break
    tryCatch({
      res <- ask_registry(q)
      cat("\n", res$answer, "\n\n", sep = "")
    }, error = function(e) cat("Error: ", conditionMessage(e), "\n\n"))
  }
}
