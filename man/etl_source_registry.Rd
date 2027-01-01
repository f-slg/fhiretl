\name{etl_source_registry}
\alias{etl_source_registry}
\title{List Source Connector Evidence and Planned Routes}
\usage{etl_source_registry()}
\description{Returns a static source capability table. Distinguishes prior synthetic
database preview evidence, local CSV and Parquet file preview, local FHIR NDJSON analytics and untested planned
routes. No package installation, network request or credential access occurs.}
\value{A data frame with source IDs, categories, candidate interfaces, driver
documentation, evidence links, integration scope, and flags for database
preview, local file preview, file analytics and database destination. Only SQLite has recorded
local analytics destination evidence.}
\details{Evidence is limited to separate candidate tests on the linked commits
and environments. It is not certification, clinical validation, proof of
compatibility with any current connection, or evidence of the entire merged
stack. Planned drivers may require additional licenses, OS libraries, billing
approval and integration work.}
\examples{
registry <- etl_source_registry()
registry[registry$db_preview_verified, c("source", "status")]
}
