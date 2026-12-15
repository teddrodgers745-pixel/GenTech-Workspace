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

## Аудит Premium Console 0.2.3

Исходная ревизия [75fe148](https://github.com/teddrodgers745-pixel/GenTech-Workspace/commit/75fe148). [Build APK №49627495746](https://github.com/teddrodgers745-pixel/GenTech-Workspace/actions/runs/49627495746) завершился успешно на main. Workflow запускается при push в main или вручную. Для проверки PR выбирайте ветку и сверяйте SHA запуска.

### Границы модулей

- ConsoleHome отображает состояние и вызывает обработчики WorkspaceScreen. Пять вложенных Navigator сохраняют вкладки. Открытие диалога из истории не должно потреблять черновик главной. При отправке стрелкой текст передаётся ChatScreen. Проверить оба пути с новым и уже открытым экраном.
- ChatScreen объединяет ввод, выбор типа, поток ответа и восстановление задач. Перед выделением GenTech Core зафиксировать тестами поведение отмены, метаданных, ошибок и повторной отправки. Сначала отделить один текстовый запрос с потоком событий от Flutter, передавая конфигурацию и адаптер провайдера явно. Сохранить выбор пресета и OAuth в effectiveConfig.
- Галерея уже доступна. Перед Artifact Engine определить связь результата с сообщением и проектом, срок жизни локального файла и поведение при его отсутствии. Для Content Studio выделять общий Dart-пакет после проверки интерфейсов на реальных сценариях.

### Порядок работ и критерии приёмки

1. На Android проверить клавиатуру и крупный шрифт, восстановление чата, смену модели, поток и отмену, вход и выход Polza и RouterAI, чтение списка MCP, просмотр сохранённого медиа. Отдельно проверить, что без ключа или с медиа-моделью стрелка оставляет текст в чате без платного запроса.
2. Ввести интерфейс защищённого хранилища и реализацию с Android Keystore. Инвентаризировать apiKey и customSearchApiKey в app_state.dart, Provider и Preset, оба OAuth-хранилища поверх core/storage.dart, token в McpServer, ключи и заголовки HTTP-инструментов. Исключить секреты из обычной сериализации и логов. Для каждой записи использовать стабильный идентификатор, записать секрет, прочитать и сравнить, затем заменить исходное значение ссылкой. Проверять результат записи настроек. При сбое оставить исходник и повторить перенос при запуске. Тесты на прерывание между шагами, повтор, недоступность хранилища и выход из аккаунта.
3. ChatStore сейчас перезаписывает весь JSON chats и отдельно currentChat. До перехода на Drift создать фикстуры с вложениями, стоимостью, пустой историей и повреждённым JSON. Импортировать исходный JSON до обработки ошибок в ChatStore.load, где ошибка может выглядеть как пустая история. В транзакции сохранить ID чатов, порядок сообщений, даты, стоимость, ссылки на файлы, текущий чат и версию импорта. Сверить содержимое перед переключением чтения. При ошибке откатить транзакцию и сохранить источник. Проверить повторный запуск без дублей и без перезаписи новых сообщений старой копией.
4. Первый сценарий Projects — создать проект, привязать существующий чат, перезапустить приложение, открыть чат из проекта. Чаты без проекта остаются в истории. Затем добавить выбор контекста Memory Engine в границах проекта и тест изоляции двух проектов.
5. Перед Agent Engine и Skills Engine определить права вызовов MCP и HTTP, лимиты шагов и стоимости, отмену и журнал без секретов. Подтверждать внешнюю запись, расходы, удаление и раскрытие данных. Для автоматизации проверить восстановление после прерывания без повторения оплачиваемого действия.

### Проверки в ветке аудита

Flutter 3.35.7, Dart 3.9.2. Зафиксирован pubspec.lock. Локально прошли 18 тестов, включая открытие истории с независимым черновиком и выбор нижней подсказки при размере окна 800×600. В пустом чате обнаружено переполнение на 47 пикселей, добавлена прокрутка. Генерация Android и патч выполнены в отдельной копии. Локальная сборка APK остановилась из-за отсутствия Android SDK. Проверки на устройстве и реальные обращения к провайдерам не выполнялись.

### Согласование интерфейса после Premium Console

[Аудит и сравнение четырёх тем](UI_AUDIT.md). Flutter 3.35.7, локальный анализ без замечаний, 26 тестов прошли. Для каждой палитры проверен контраст ≥ 4,5:1 для основных пар текста и фона, включая надписи на акценте. Проверены повторное чтение темы, сохранение черновика в диалоге 320×700, переключатель и возврат на вкладку MCP 360×800. Полная проверка доступности и Android на устройстве остаётся открытой.

Далее объединить переходы к настройкам и MCP с сохранением контекста чата. Затем провести проверку подключений на устройстве и перейти к защищённому хранению секретов перед миграцией истории и Projects.

### 0.2.5 — чат, история и настройки

[Изменения и рендеры](CONSOLE_0.2.5.md). Ветка основана на 3f38428. Объединены переходы к настройкам, MCP и галерее, общий список чатов используется также в боковой панели. Категории настроек создаются при первом посещении и сохраняют состояние в памяти. Локально Flutter 3.35.7, flutter analyze без замечаний, flutter test 29/29. Дополнительные тесты охватывают два одновременных черновика, возврат через MCP, переход из выбора модели, поиск, сохранение названия и подтверждение удаления. Схема данных не менялась.

Следующий этап — проверка на Android, затем защищённое хранилище с тестами переноса и восстановления после прерывания. Для HTTP-инструментов остаются два входа со своими списками. Перед выделением общего репозитория проверить актуальность после редактирования с другой вкладки.
