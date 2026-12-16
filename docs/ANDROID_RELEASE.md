# Подпись обновлений Android

APK из Build APK предназначен для проверки. Flutter по умолчанию использует временный debug-ключ runner. Подписи сборок 0.2.5 и 0.3.0 различаются. Сохраняйте установленное приложение с данными. Для обновления этой установки нужен исходный закрытый ключ. Получить его из APK невозможно.

## Проверка пары APK

Нужны Python 3, Java 17 и Android SDK Build Tools 35 с aapt и apksigner в PATH.

```sh
python3 tools/android_release.py check previous.apk candidate.apk
```

Команда проверяет подписи обоих APK, идентификатор app.gentech.workspace, совпадение единственного подписанта и строгое увеличение versionCode. Код выхода 1 блокирует выпуск. Ротация сертификатов не поддерживается. На отдельном тестовом устройстве проверьте установку первой версии и обновление через adb install -r, открытие истории, вложений, ключей, OAuth и MCP.

## Постоянная подпись на доверенном компьютере

Используйте только проверенный артефакт из доверенной ревизии. Сверьте SHA-256 архива с GitHub Actions до извлечения. Проверка подписи временного APK сама по себе не подтверждает происхождение кода. Ключ хранится у владельца вне репозитория и CI. Сохраните защищённую резервную копию ключа и паролей. Не передавайте их через чат, аргументы команды или файлы проекта.

Для первой установки новой серии создайте ключ только при отсутствии существующего ключа выпуска. Пример для локального терминала с интерактивным вводом пароля.

```sh
keytool -genkeypair -keystore ~/workspace-release.p12 -alias workspace -keyalg RSA -keysize 4096 -validity 12000
keytool -list -v -keystore ~/workspace-release.p12 -alias workspace
python3 tools/android_release.py sign app-release.apk workspace-8.apk --keystore ~/workspace-release.p12 --alias workspace --first-certificate SHA256_FROM_KEYTOOL
```

Замените SHA256_FROM_KEYTOOL на отпечаток сертификата SHA-256. Сохраните подписанный APK как эталон. Для всех следующих выпусков используйте предыдущий опубликованный APK и тот же ключ.

```sh
python3 tools/android_release.py sign app-release.apk workspace-9.apk --keystore ~/workspace-release.p12 --alias workspace --previous workspace-8.apk
python3 tools/android_release.py check workspace-8.apk workspace-9.apk
```

Подпись выполняется во временном каталоге рядом с результатом. Выходной файл появляется после проверки, существующий файл не заменяется. Используйте локальную файловую систему с поддержкой жёстких ссылок. При смене подписи обновление блокируется. Не обходите ошибку через --first-certificate.
