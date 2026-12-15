# Premium Console 0.2.3

- Reconstructed baseline: Foundation archive + patches 0.2.0 through 0.2.2 + title test correction.
- Home presentation extracted to ConsoleHome. Six live shortcuts, compact model selector, real local artwork and bottom composer; no fake project/agent features.
- Existing nested navigator shell and provider settings preserved. The home arrow submits through ChatScreen for text models. Missing credentials, media model, or unresolved type keep the draft for manual confirmation. No new API client or retry logic.
- The model sheet is the existing QuickAccessSheet; changes in manual type are synchronized with a retained chat.
- Existing four destinations retained; design-specific geometry is local to the workspace. Other screens retain their existing behavior and theme.
- Added narrow-phone layout assertions for composer location and disabled/enabled send.
- Artwork is cropped from the generated GenTech design reference; no network fetch at render time.
- Validation here: git diff --check and binary patch application to clean reconstructed baseline. Flutter analyze/test/build not run (SDK unavailable). Real device behavior and payment paths need smoke testing.
