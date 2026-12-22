# GenTech Workspace 0.4.0 · Интеграция Polza

Polza — основное подключение для новых установок. Если в приложении осталась сессия RouterAI или диалоги с этим подключением, вход RouterAI остаётся доступным. Сохраняются ручные подключения, проекты и история. Старые чаты не переключаются на другого провайдера автоматически.

## Что удалось проверить

Сравнили код версии 0.3.8 и изменения 0.4.0 с [указателем документации](https://polza.ai/docs/llms.txt), 28 разделами справочника API и 24 руководствами. Проверили [публичный каталог](https://polza.ai/api/v1/models?include_providers=true&include_capabilities=true) без ключа. В снимке 380 записей, включая 258 чатов, 33 модели изображений и 25 видеомоделей. Список зависит от времени, настроек аккаунта и доступных площадок. Наличие модели в каталоге не гарантирует её доступность или поддержку всех функций в GenTech.

Для основного маршрута модели (`top_provider`) в 159 записях заявлена поддержка выбора усилия. Из них **121 содержит список уровней**, ещё 38 подтверждают только поддержку параметра. У 76 записей параметр отклоняется. У 145 нет статуса, включая модели других типов. Эти числа относятся к записям, а не к числу площадок.

| Модель в снимке | Варианты в GenTech | Как передаётся выбор |
| --- | --- | --- |
| GPT-5 | Minimal, Low, Medium, High | `reasoning.effort`. Площадка игнорирует выключение |
| GPT-5.4 | Выкл., Low, Medium, High, X-High | Для выключения передаётся `none` |
| Claude Opus 4.7 | Low, Medium, High, Max | `reasoning.type=adaptive` и `effort_level`. Специальное руководство не перечисляет X-High, хотя он есть в каталоге |

Проверка всех 380 записей включала разбор и сохранение уровней в кэше. Статус поддержки сообщает Polza. Модель может выбрать другую глубину работы. Уровень в карточке ответа показывает запрос пользователя, а число токенов мышления берётся из статистики сервера, когда оно есть. Идентификатор модели в ответе API сам по себе не подтверждает, на какой инфраструктуре выполнен запрос.

## Карта возможностей

| Направление | Что было в 0.3.8 | Что доступно в 0.4.0 и что осталось |
| --- | --- | --- |
| Вход | OAuth с PKCE и ручной ключ | Сохранены оба способа. Polza выведена на первый план. Ошибка 401 в чате не удаляет подключение автоматически. Нужен тест возврата из браузера на Android |
| Деньги | Приложение обращалось к нескольким адресам, могло показать общий статус вместо суммы | Кошелёк и доступная сумма берутся из `/api/v2/balance`. Лимит, остаток, период и расходы ключа за день, неделю, месяц и всё время берутся из `/api/v1/key`. Отсутствие данных отличается от явного нуля и отсутствия лимита |
| Модели | Загрузка списка без запроса подробной матрицы возможностей | При обновлении каталога Polza приложение запрашивает `include_providers` и `include_capabilities`. Поддержка, проверенные значения и возможность выключения учитываются отдельно. Поиск через `/models/catalog` и просмотр даты проверки в интерфейсе пока отсутствуют |
| Мышление | Minimal мог превращаться в Low, смешивались варианты разных площадок | Приоритет у основной площадки. Отклонённый или игнорируемый параметр скрывается. Если поддержка известна без списка, варианты приложения обозначены в шторке, «Авто» оставляет выбор серверу. Для Opus 4.7 и новее используется адаптивный режим. Суффикс `@reasoning_effort=…` исключает повтор в теле |
| Длинный ответ | Ожидание ограничивалось минутой, причина остановки терялась | Для Polza ожидание начала ответа и паузы между порциями потока увеличены до 5 минут, при High, X-High и Max до 10 минут. Лимит длины, обрыв, фильтр, ошибка и пустой ответ различаются. Тайм-ауты самого сервера и сети остаются |
| Продолжение | Можно было перегенерировать ответ, часть повторов выполнялась автоматически | При обрыве или лимите длины последний непустой текст можно продолжить. Прежняя часть остаётся, отправляется новое сообщение с историей. Это отдельный потенциально платный запрос. Автоповтор чата при HTTP 400 или пустом результате убран. Нет гарантии бесшовного продолжения кода |
| Сведения об ответе | Краткая сумма и число токенов | У новых ответов по нажатию доступны адрес сервиса, запрошенная модель, модель в API, запрошенное мышление, завершение и доступные поля статистики. Старым ответам метаданные не приписываются |
| Цена и токены | Уже учитывались расходы нескольких этапов и `cost_rub` | Обрабатывается завершающее событие потока с пустым `choices`. Токены из кеша входят во входные, токены мышления — в выходные. Поиски считаются отдельно. Цена в рублях выводится до четырёх знаков после запятой. Пересчёт в другие валюты ориентировочный. При пропуске статистики итог по чату может быть неполным |
| Контекст | Передаётся текст истории, инструкции проекта и включённая память | Ещё нет точного счётчика заполнения контекста до отправки. Прежние вложения автоматически не прикрепляются повторно. Нужны управление историей и предупреждение о превышении окна |
| Маршрутизация | Обычно площадку выбирает агрегатор | Основная площадка из каталога может отличаться от фактической при переключении маршрута. Нужны настройка допустимых площадок, признак неофициального доступа, политика запасного маршрута и ограничение цены |
| Поиск | Нативный режим, поиск через поставщика и отдельную модель | Сохранены три режима. У Polza доступен плагин web. Нативный поиск может перейти на Яндекс по правилам сервиса. В подробностях есть число поисков при наличии данных. Выбор движка и разбор цены каждого шага ещё не реализованы |
| Инструменты и MCP | Локальный цикл вызова HTTP и MCP с проверками разрешений | Приложение не выполняет вызов при явно оборванном шаге. Подключение MCP-сервера самой Polza с отдельными правами и платные серверные инструменты требуют самостоятельной настройки и ограничений. Лимит `spend_cap` у сервиса мягкий |
| Вложения | Фото и текстовые файлы, включая код и CSV | В чате есть JPEG, PNG, GIF, WebP до 8 МБ и вставка текста. Для PDF, аудио и видео нужны проверка входных форматов модели и управление загрузкой. Плагины file-parser и response-healing не подключены |
| Изображения и видео | Генерация, опрос статуса, сохранение незавершённых задач и галерея | Основной путь Polza — создание задания Media и чтение по ID. Стоимость из ответа приоритетна, расчёт по тарифу не покрывает все комбинации. Увеличение разрешения и продление через операции Media ещё не добавлены |
| Хранение медиа | Локальные файлы и ссылки | По документации ссылки на результаты Media могут перестать работать через 7 дней. Нужна проверка локальной копии и восстановления загрузки. Управление удалённым хранилищем, закреплением и удалением файлов пока отсутствует |
| Голос | Системная озвучка | Для синтеза и распознавания через Polza нужны отдельные вызовы Audio, поддерживаемые голоса, форматы и цена. Системную озвучку сохраняем |
| Responses и JSON | Основной диалог идёт через Chat Completions. Responses доступен отдельным инструментам | Перевод основного диалога на Responses, сжатие контекста и режим строгой JSON-схемы ещё не сделаны |
| История и кеш | Локальная история SQLite, автоматическое кеширование зависит от провайдера | Нужна сверка с историей генераций текущего ключа, особенно при обрыве. Явное управление `cache_control` не добавлено |
| Другие API | Локальные пресеты и проекты | Организационные пресеты, Embeddings и SystemOne не интегрированы. Отдельно оценить пользу для поиска по проектам и требования к правам |

## Приоритеты следующего выпуска

1. **Сверка расходов.** Сохранять ID запроса и сверять недостающую стоимость с историей текущего ключа. При ошибке сверки показывать неизвестную сумму. Проверить многошаговый поиск, обрыв до финальной статистики и повторное открытие диалога.
2. **Контекст длинных чатов.** Показывать размер окна модели и отдельно фактическую статистику прошлого запроса. Для будущего сообщения обозначать приблизительность оценки. Дать пользователю выбрать, какую часть истории включать.
3. **Сохранность медиа.** Проверять локальный файл после загрузки. Тестировать перезапуск, пропадание сети, истечение ссылки и расчёт цены видео при разной длительности и разрешении.
4. **Контроль маршрута.** Дать выбрать явную площадку и допустимость резервного маршрута. Подбирать уровни мышления для выбранной площадки. До запуска платных серверных инструментов объяснять ограничения бюджета.

## Где проверять в проекте

- Каталог и отправка параметров находятся в `lib/core/providers/polza_api.dart`, `lib/core/catalog/parsing/polza_parser.dart` и `lib/core/generation/active_model_controller.dart`.
- Сведения о средствах находятся в `lib/core/auth/polza_auth_service.dart` и `lib/widgets/polza_auth_section.dart`.
- Обработка потока, сохранение и показ ответа находятся в `lib/services/chat_service.dart`, `lib/screens/chat_screen.dart`, `lib/core/models/message_part.dart` и `lib/features/chat/widgets/response_summary.dart`.
- Проверки находятся в `test/polza_contract_test.dart` и `test/chat_response_stream_test.dart`. Использовались образцы ответов и локальный HTTP-сервер. Проверка не включала расход средств, вход в личный аккаунт или испытания на физическом устройстве.

## Источники Polza

### Справочник API

- [POST Audio Speech](https://polza.ai/docs/api-reference/audio/speech.md) · `POST /v1/audio/speech`
- [POST Audio Transcriptions](https://polza.ai/docs/api-reference/audio/transcriptions.md) · `POST /v1/audio/transcriptions`
- [POST Chat Completions](https://polza.ai/docs/api-reference/chat/completions.md) · `POST /v1/chat/completions`
- [POST Embeddings](https://polza.ai/docs/api-reference/embeddings/create.md) · `POST /v1/embeddings`
- [История генераций](https://polza.ai/docs/api-reference/history/generations.md)
- [POST Images Generations](https://polza.ai/docs/api-reference/images/generations.md) · `POST /v2/images/generations`
- [Введение в API](https://polza.ai/docs/api-reference/introduction.md)
- [POST Media](https://polza.ai/docs/api-reference/media/create.md) · `POST /v1/media`
- [POST Media Operations](https://polza.ai/docs/api-reference/media/operations.md) · `POST /v1/media/{id}/operations`
- [GET Media Status](https://polza.ai/docs/api-reference/media/status.md) · `GET /v1/media/{id}`
- [GET Models Catalog](https://polza.ai/docs/api-reference/models/catalog.md) · `GET /v1/models/catalog`
- [GET Models](https://polza.ai/docs/api-reference/models/list.md) · `GET /v1/models`
- [GET Balance v2](https://polza.ai/docs/api-reference/other/balance-v2.md) · `GET /v2/balance`
- [GET Balance (устарел)](https://polza.ai/docs/api-reference/other/balance.md) · `GET /v1/balance`
- [GET Key](https://polza.ai/docs/api-reference/other/key.md) · `GET /v1/key`
- [Создать пресет](https://polza.ai/docs/api-reference/presets/create.md) · `POST /v1/presets`
- [Удалить пресет](https://polza.ai/docs/api-reference/presets/delete.md) · `DELETE /v1/presets/{ref}`
- [Получить пресет](https://polza.ai/docs/api-reference/presets/get.md) · `GET /v1/presets/{ref}`
- [Список пресетов](https://polza.ai/docs/api-reference/presets/list.md) · `GET /v1/presets`
- [Изменить пресет](https://polza.ai/docs/api-reference/presets/update.md) · `PATCH /v1/presets/{ref}`
- [POST Responses](https://polza.ai/docs/api-reference/responses/create.md) · `POST /v1/responses`
- [Удалить файл](https://polza.ai/docs/api-reference/storage/delete-file.md) · `DELETE /v1/storage/files/{id}`
- [Информация о файле](https://polza.ai/docs/api-reference/storage/get-file.md) · `GET /v1/storage/files/{id}`
- [Сохранить файл навсегда](https://polza.ai/docs/api-reference/storage/keep.md) · `PATCH /v1/storage/files/{id}/keep`
- [Список файлов](https://polza.ai/docs/api-reference/storage/list-files.md) · `GET /v1/storage/files`
- [Статистика хранилища](https://polza.ai/docs/api-reference/storage/stats.md) · `GET /v1/storage/stats`
- [Загрузить файл](https://polza.ai/docs/api-reference/storage/upload.md) · `POST /v1/storage/upload`
- [POST Systemone](https://polza.ai/docs/api-reference/systemone/create.md) · `POST /v1/systemone`

### Руководства

- [Текстовые запросы](https://polza.ai/docs/gaidy/chat-completions.md)
- [Пресеты чата](https://polza.ai/docs/gaidy/chat-presets.md)
- [Начало работы](https://polza.ai/docs/gaidy/getting-started.md)
- [OpenAI GPT-5.4 Image 2](https://polza.ai/docs/gaidy/gpt-5-4-image-2.md)
- [Grok Image](https://polza.ai/docs/gaidy/grok-imagine.md)
- [MCP-сервер](https://polza.ai/docs/gaidy/mcp.md)
- [Передача медиа на вход](https://polza.ai/docs/gaidy/media-input.md)
- [Получение списка моделей](https://polza.ai/docs/gaidy/models.md)
- [Nano Banana 2](https://polza.ai/docs/gaidy/nanobanano-2.md) · `POST /v1/media`
- [OAuth PKCE](https://polza.ai/docs/gaidy/oauth-pkce.md)
- [Плагины](https://polza.ai/docs/gaidy/plugins.md)
- [Выбор провайдера](https://polza.ai/docs/gaidy/provider-selection.md)
- [Seedance 2](https://polza.ai/docs/gaidy/seedance-2.md)
- [Серверные инструменты](https://polza.ai/docs/gaidy/server-tools.md)
- [Структурный вывод](https://polza.ai/docs/gaidy/structured-output.md)
- [Вызов функций (Tool Calling)](https://polza.ai/docs/gaidy/tool-calling.md)
- [Неофициальные провайдеры](https://polza.ai/docs/gaidy/unofficial-providers.md)
- [Veo 3.1](https://polza.ai/docs/gaidy/veo-3-1.md)
- [Поиск в интернете](https://polza.ai/docs/gaidy/web-search.md)

### Особенности работы

- [Алиасы параметров](https://polza.ai/docs/osobennosti/aliases.md)
- [Кеширование запросов](https://polza.ai/docs/osobennosti/caching.md)
- [Конфиденциальность](https://polza.ai/docs/osobennosti/privacy.md)
- [Reasoning Tokens](https://polza.ai/docs/osobennosti/reasoning-tokens.md)
- [Учет средств (Usage)](https://polza.ai/docs/osobennosti/usage.md)
