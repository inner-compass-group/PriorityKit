# Contributing

Thanks for helping. Before a pull request:

1. `swift test` passes.
2. `python3 Tools/spec-rules.py` passes: every rule in SPEC.md has a test that names it.
3. A new rule gets a number in SPEC.md, a test that names it, and a good and a bad example under `examples/`.
4. A new public call or optional field raises the middle version number in `Sources/PriorityKit/Conformance.swift` and gets a CHANGELOG line. Nothing that changes the meaning of an existing field: that needs a `-v2` format.
5. No dependencies.

Questions and ideas: open an issue.
