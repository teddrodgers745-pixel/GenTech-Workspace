# GenTech Workspace — Premium Console 0.2.3

Flutter-приложение для работы с AI. С главной страницы доступны чаты, выбор модели, галерея, HTTP-инструменты, MCP и история. Стрелка отправляет запрос текстовой модели при наличии подключения. Для медиа параметры и отправка подтверждаются в чате.

## Проверка

В CI используется Flutter 3.35.x и Java 17. Из корня репозитория запустите:

```sh
flutter pub get
flutter analyze
flutter test
```

Android-проект генерируется в [Build APK](.github/workflows/build.yml). Для проверки ветки выберите её в Actions → Build APK → Run workflow. После успешной сборки скачайте артефакт `gentech-workspace-apk`. При локальной сборке повторите генерацию Android и применение `tools/android_patch.py` из workflow в чистой копии.

Android ID — `app.gentech.workspace`. Данные GenTech Chat автоматически не переносятся. В текущей версии часть ключей хранится в SharedPreferences. Не публикуйте содержимое настроек.

[Аудит и план развития](docs/FOUNDATION.md) · [Изменения консоли](docs/CONSOLE_0.2.3.md) · [Правила разработки](AGENTS.md)
