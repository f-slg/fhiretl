\name{etl_checkpoint}
\alias{etl_checkpoint}
\title{Read the current committed fhiretl checkpoint}
\usage{etl_checkpoint(con, table)}
\arguments{
  \item{con}{Valid RSQLite connection.}
  \item{table}{Managed lowercase destination identifier.}
}
\description{
Returns the current committed snapshot's manifest. This function does not
create a checkpoint when one is absent and does not change the destination.
It does not verify the rows of the table; \code{\link{etl_run}} does.
}
\value{A list containing provenance metadata, or NULL if absent.}
\seealso{\code{\link{etl_run}}}
