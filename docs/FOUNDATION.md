# Foundation 0.1.0

## Implemented
- Independent Android identity and application name; Dart package renamed, tests updated.
- Workspace entry screen and existing chat/settings/gallery routes.
- Existing features carried forward unchanged as a migration baseline, not claimed as independently verified.
- CI adds tests and verifies Android ID before build.

## Deferred / known risks
- Secure storage migration; legacy SharedPreferences paths remain. No credential import from old Android app.
- OAuth uses loopback callbacks in legacy code; actual provider login needs a device smoke test.
- No extraction into shared packages yet: dependency graph must be untangled with regression tests.
- No autonomous task engine, projects, memory, or document generation added in this milestone.
- Existing dependencies include unpinned versions; capture a resolved lockfile after successful CI.

## Acceptance
1. CI analyze, test and APK build succeed.
2. Install alongside legacy app; verify label and distinct package.
3. Open new chat, continue chat, open gallery/settings, switch theme.
4. Configure a provider; verify streaming, OAuth, tool call and media generation on device.
5. Confirm no legacy application data changed.

## Next
Secure storage, project database and context interfaces. Start with one vertical slice (create project, attach chat, persist and reopen), then extract provider/tool interfaces for the agent runtime.
