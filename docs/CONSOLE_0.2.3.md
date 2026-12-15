# Premium Console 0.2.3

- Reconstructed baseline: Foundation archive + patches 0.2.0 through 0.2.2 + title test correction.
- Home presentation extracted to ConsoleHome. Six live shortcuts, compact model selector, real local artwork and bottom composer; no fake project/agent features.
- Existing nested navigator shell and provider settings preserved. The home arrow submits through ChatScreen for text models. Missing credentials, media model, or unresolved type keep the draft for manual confirmation. No new API client or retry logic.
- The model sheet is the existing QuickAccessSheet; changes in manual type are synchronized with a retained chat.
- Existing four destinations retained; design-specific geometry is local to the workspace. Other screens retain their existing behavior and theme.
- Added narrow-phone layout assertions for composer location and disabled/enabled send.
- Artwork is cropped from the generated GenTech design reference; no network fetch at render time.
- Validation here: git diff --check and binary patch application to clean reconstructed baseline. Flutter analyze/test/build not run (SDK unavailable). Real device behavior and payment paths need smoke testing.

## Premium Dark — следующий вариант главной

[Рендер виджет-теста 360×800](console-preview.png) с примером пустого диалога. В приложении отображаются только локальные чаты. На главной используется изображение из assets/design, приветствие зависит от локального времени при отрисовке.

- «Спросить AI» открывает новый чат. «Исследовать тему» и «Создать документ» применяют к введённой теме редактируемый шаблон. Повторный выбор заменяет предыдущий префикс. Шаблоны сами не вызывают модель, не запускают поиск и не создают файл.
- Стрелка в нижнем поле сохраняет поведение 0.2.3. Выбор модели и пресетов открывает существующие панели. Установленный пресет влияет на следующие запросы.
- Остальные карточки открывают галерею, HTTP-инструменты и историю. Внизу доступны главная, чаты, галерея, MCP и настройки. В шапке остаются смена темы и настройки.
- При проверке на телефоне проверить доступность подсказок и навигации с клавиатурой, крупным текстом и при смене темы. Проекты и агенты появятся после реализации соответствующих модулей.
