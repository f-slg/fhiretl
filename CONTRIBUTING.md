# Contributing

Use synthetic fixtures only. File an issue describing expected behavior,
scope and reproducible steps, without clinical or personal payloads. For a
patch, add focused tests of success and failure, keep published function
contracts stable, and run tests and R CMD check on the proposed version.

GitHub Actions checks Windows and macOS. Check Linux on your own computer with
`tools/check-linux.sh`, which needs podman and runs current R and R 4.1.

Do not duplicate the fhirviews transformation engine; report upstream
FHIRPath and ViewDefinition issues to its repository. Do not merge new
destination adapters before proving their DDL, rollback and recovery behavior.
Benchmarks must report versions, input identity and equivalent outputs.
