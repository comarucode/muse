# Muse для Android

Проект извлечён из вложенного архива исходников в muse.apk. Совпадение кода с установленной версией по поведению не проверено.

Для обычной сборки нужны Flutter 3.50.2 с Dart 3.14.2, Android SDK 36 и JDK 17 или 21. В корне проекта выполните

```sh
flutter pub get
flutter test test
flutter build apk --release --target-platform android-arm64 --no-tree-shake-icons
```

Результат появится в build/app/outputs/flutter-apk/app-release.apk. В обычной сборке включён SoundCloud, в dev-сборке также YouTube. В проекте сохранены обе конфигурации источников.

Вход в приложение находится в lib/main.dart, навигация в lib/shell.dart, экраны в lib/screens, плеер в lib/player.dart. Связь с Android реализована в android/app/src/main/kotlin.

Для переносимости убрана привязка AAPT2 к Termux. Gradle запускается через Bash. В Termux путь к локальному AAPT2 можно указать в пользовательском файле ~/.gradle/gradle.properties.

Для dev-сборки с исходниками и исходной подписью используй dev.py по инструкции в README.md.
