# Remaining existing database configurations: latest candidate QA

Runtime exact b07a3085ea22d09f749ba41f4b1524056eaba839 unchanged. Exact full
chain fhircore af19c2e66c9910ada47d05b273dc464cea5b518f, fhirbuild 5d9c4b6a7c03db4170782bd53c7e37a344498c77, fhirviews 8c5f4805699398f66080965fe4de7cf87510d8de.
Previously verified configurations only: MariaDB11.4.5 (prior image digest
49117dcc565cf51aa57ac5fca59ab31213402ff0eae6ffc13c46a37b938f7e4b;
RMariaDB1.4.0); ClickHouse26.8.76.5 official
29a2d71d76dd570e9639b29ff2bbc7320525a526147d7d256bc9d4436306d0fe
official Unicode ODBC1.7.0 archive SHA-256
7cbabbb06e8956d7de4223074d7ba7d84731383192a3507ea76db259df5fea82,
R odbc1.7.2; H2 embedded memory 2.5.252 exact JAR SHA-256
90b11dc413da82070ef15fc943282c1408e6ffd34fa68998335fea8603b5ff20,
DBI1.4.0, RJDBC0.2-10, rJava1.0-18, Temurin21.0.9+10. All previously
recorded synthetic local fixture routes with exact same driver/configuration.

MariaDB bound SQL, explicit read-only transaction and lexical integer/decimal,
UTC/null and bounded R4 preview; ClickHouse only static reviewed SELECT with
fixture read-only role, no prepared/generic ODBC claim; H2 only explicit
`h2-rjdbc` embedded-memory strategy, generic DBI/JDBC intentionally refused.
Strict literal FHIR JSON resource shape and local typed identity views added
to previous graphs; these are not clinical/profile/terminology checks. Local
synthetic services only, no real data, no proprietary EULA, no new engine
count, no runtime or main/release change, no artifact upload.
