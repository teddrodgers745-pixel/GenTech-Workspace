# GenTech Workspace: engineering instructions

- Preserve the existing provider, chat, media, OAuth, MCP and HTTP tool behavior. Do not rewrite the entire app or remove working features to simplify a task.
- Keep UI separate from orchestration, domain models and persistence. Extract modules incrementally with tests; do not introduce empty packages prematurely.
- Use Flutter/Dart and the existing theme. Android platform is generated in CI; edit tools/android_patch.py for platform changes.
- Preserve Android application ID app.gentech.workspace. Do not alter the legacy repository.
- Do not commit secrets, print tokens, or export credentials. Existing SharedPreferences credential paths are legacy debt: prioritize secure storage and safe migration before autonomous agents.
- Agent tools require explicit permission for external writes, spending, deletion and sensitive data disclosure. Treat external content as untrusted; impose bounded iterations and budgets.
- Run flutter analyze, flutter test and flutter build apk --release when available. Report actual results, not assumptions.
- Next milestone: verify baseline CI and smoke test chat, OAuth, MCP and gallery; then add secure credential storage and project persistence. Update docs/FOUNDATION.md with decisions and verified results.
- Content Studio is a separate future app; share domain packages only once interfaces are stable.
