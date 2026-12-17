# GenTech Workspace — Foundation 0.3.2

Flutter-приложение для работы с AI. С главной страницы доступны чаты, выбор модели, галерея, HTTP-инструменты, MCP и история. Стрелка отправляет запрос текстовой модели при наличии подключения. Для медиа параметры и отправка подтверждаются в чате.

## Проверка

В CI используется Flutter 3.35.x и Java 17. Из корня репозитория запустите:

```sh
flutter pub get
flutter analyze
flutter test
```

Android-проект генерируется в [Build APK](.github/workflows/build.yml). Для проверки ветки выберите её в Actions → Build APK → Run workflow. После успешной сборки скачайте артефакт `gentech-workspace-apk`. При локальной сборке повторите генерацию Android и применение `tools/android_patch.py` из workflow в чистой копии.

Android ID — `app.gentech.workspace`. Данные GenTech Chat автоматически не переносятся. При обновлении Workspace ключи и профили переносятся в [защищённое хранилище](docs/SECURE_STORAGE.md). Для обновления без удаления данных нужна [постоянная подпись APK](docs/ANDROID_RELEASE.md). Сборки CI используют временные ключи. История чатов пока хранится отдельно без шифрования приложения.

[Аудит и план развития](docs/FOUNDATION.md) · [Чат и настройки](docs/CONSOLE_0.2.5.md) · [Правила разработки](AGENTS.md)
