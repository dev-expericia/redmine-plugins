# Contributing

## Reporting a bug

Open an issue with the plugin and its version, your Redmine version, the steps, what you expected and what happened.
Remove names, addresses and ticket text from anything you paste.

Security problems: see [SECURITY.md](SECURITY.md), not a public issue.

## Sending a change

1. Branch from `main`.
2. Add a test that fails without your change. Use made-up data.
3. Run `./test.sh` (needs only Docker). All tests must pass.
4. Add a line to `CHANGELOG.md`.
5. Open a pull request against `main`.

Contributions are accepted under the project's licence, GPL version 2 or later.
