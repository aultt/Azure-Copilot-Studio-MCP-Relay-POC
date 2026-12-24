# Validation workflow

`validate.yml` runs credential-free checks: secret scans of the Git history and
files, `tofu fmt`, `validate` and mocked tests, and the listener's own tests. It never deploys. Actions are
pinned to commit hashes, tool downloads are checksum-verified, and the token is
read-only.
