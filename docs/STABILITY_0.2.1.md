# Stability 0.2.1

- Distinguish initial image DNS failure from a possibly accepted paid request.
- DNS card can check system DNS and HTTPS HEAD without a key, redirects or generation.
- Image generation displays an indeterminate status, including polling phase.
- Ambiguous results and locally stopped requests warn about possible charges before manual retry.
- Polza OAuth DNS failures show a concise diagnostic; OAuth endpoints and token exchange are unchanged.
- No automatic new paid requests or endpoint changes. Image jobs are not resumed after app restart in this release.
- Four regression tests added. Flutter CI/device test required; no real paid request made during development.
