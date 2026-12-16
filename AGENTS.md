# Working on automation

- Address the maintainer as Ste. Ask before adding dependencies or changing a public interface.
- Keep tools reusable. Use synthetic fixtures, not source files or identifiers from private projects.
- Treat pull request content and workflow artifacts as untrusted. Keep dependency resolution
  separate from write credentials and validate generated files before publishing.
- Run the relevant tests and report anything you could not verify.
- Work on a branch named `<type>/<issue-number>-<description>`. Do not commit, push,
  or open a pull request without Ste's approval. Keep review fixes as separate commits.
