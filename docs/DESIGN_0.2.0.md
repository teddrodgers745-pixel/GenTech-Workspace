# Design 0.2.0 — Premium Dark

- Graphite/copper palette, system sans-serif chrome, compact shared controls.
- Home dashboard with vector DNA mark, real tool shortcuts, recent chats and history screen.
- Existing saved theme, font and credentials are retained. New installs default to dark and Roboto.
- Navigation only exposes implemented features; Projects and Agents are not yet implemented.
- Chat output now consumes paced chunks through a single UI path. Metadata is forwarded separately.
- No provider, OAuth, MCP protocol, or Android application ID changes.
- Flutter analyze/test/build and device validation pending CI; the patch was checked against Foundation sources locally. Catalog parser tests from Foundation 0.1.1 are intentionally untouched.
