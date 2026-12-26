# Smart Calculator - iOS приложение

## Создание проекта в Xcode

Поскольку Xcode проект не может быть создан текстовым файлом, выполните следующие шаги:

### Шаг 1: Создайте новый проект

1. Откройте Xcode
2. File → New → Project
3. Выберите **iOS** → **App**
4. Нажмите **Next**
5. Заполните данные:
   - **Product Name**: `SmartCalculator`
   - **Team**: выберите ваш Apple ID
   - **Organization Identifier**: `com.yourname` (замените на свой)
   - **Interface**: `SwiftUI`
   - **Language**: `Swift`
   - **Storage**: `None` (или Core Data если нужно)
6. Нажмите **Next** и выберите папку для сохранения

### Шаг 2: Добавьте файлы

Удалите автоматически созданные файлы (ContentView.swift, etc.) и добавьте файлы из этой папки:

- `SmartCalculatorApp.swift`
- `ContentView.swift`
- `CalculatorViewModel.swift`
- `NetworkManager.swift`
- `Info.plist`

Для добавления: перетащите файлы в навигатор проекта или используйте **File → Add Files to "SmartCalculator"**

### Шаг 3: Настройте Info.plist

Убедитесь, что Info.plist содержит необходимые разрешения:

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Приложение ищет устройство ESP32 в локальной сети</string>
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
</dict>
```

### Шаг 4: Соберите и запустите

1. Подключите iPhone к Mac
2. Выберите ваш iPhone как целевое устройство
3. Нажмите **Product → Run** (или Cmd+R)

## Структура файлов

```
SmartCalculator/
├── SmartCalculatorApp.swift    # Точка входа приложения
├── ContentView.swift           # Главный экран (UI)
├── CalculatorViewModel.swift   # Бизнес-логика
├── NetworkManager.swift        # Сетевые запросы
└── Info.plist                  # Конфигурация приложения
```

## Минимальные требования

- iOS 15.0+
- Xcode 13+
- Swift 5.5+

## Настройка после установки

1. При первом запуске разрешите доступ к локальной сети
2. Нажмите на "Нажмите для поиска устройств"
3. Выберите найденное устройство ESP32 или введите IP вручную
4. Укажите URL прокси-сервера в настройках (⚙️)
