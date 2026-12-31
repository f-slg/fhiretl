# Security and data handling

The project is an early development preview. It is not certified for clinical
production, not a security or legal compliance guarantee, and not a medical
device. Do not publish or attach real PHI, access tokens, database credentials,
or unredacted logs to an issue. Use synthetic minimal examples.

Report suspected vulnerabilities through the maintainer's GitHub profile
contact route (https://github.com/f-slg) rather than an issue with sensitive
details. In deployments, use least-privilege credentials, encryption and
auditing appropriate to the institution and jurisdiction.

`etl_run()` reads local files and writes to SQLite. The previews read from the
connection that the caller opens. `etl_transaction_preview()` can send only to a
test server at 127.0.0.1. No authorization flow is implemented. Treat manifest
hashes as potentially sensitive and keep databases under authorized controls.
