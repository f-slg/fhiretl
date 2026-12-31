\name{etl_source_plan}
\alias{etl_source_plan}
\title{Create an Offline Source Planning Record}
\usage{etl_source_plan(source, connection = NULL, require_verified = FALSE)}
\arguments{
\item{source}{One exact source ID from \code{etl_source_registry()}.}
\item{connection}{Optional caller-owned DBI connection or MongoDB collection,
class inspection only; no connection methods are invoked or object retained.
Only documented synthetic-tested database routes accept this argument.}
\item{require_verified}{If TRUE reject planned sources without evidence.}
}
\description{Returns metadata for planning an explicit driver route.
Does not connect to a database, execute queries, import credentials or
install drivers.}
\value{A redacted list with source capability metadata and explicit negative
flags for runtime identity checks, read-only verification, network access
and execution authorization.}
\details{Connection class inspection does not prove server identity, version,
validity, trust, or permissions. It cannot distinguish MySQL and MariaDB
when using the same RMariaDB connection class. Caller-managed connections
must separately enforce least privilege and reviewed SQL/filters. For planned
engines, the documented gate must be completed before enabling execution.}
\examples{
etl_source_plan("sqlite", require_verified = TRUE)
etl_source_plan("oracle")
}
