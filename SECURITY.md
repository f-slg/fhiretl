# Security and data handling

The project is an early development preview. It is not certified for clinical
production, not a security or legal compliance guarantee, and not a medical
device. Do not publish or attach real PHI, access tokens, database credentials,
or unredacted logs to an issue. Use synthetic minimal examples.

Report suspected vulnerabilities through the maintainer's GitHub profile
contact route (https://github.com/f-slg) rather than an issue with sensitive
details. In deployments, use least-privilege credentials, encryption and
auditing appropriate to the institution and jurisdiction.

The MVP performs local file reads and SQLite writes; no FHIR server write,
authorization flow, or external data transfer is implemented. Treat manifest
hashes as potentially sensitive and keep databases under authorized controls.
