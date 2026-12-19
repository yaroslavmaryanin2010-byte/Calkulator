# Smart Calculator

Калькулятор с AI-помощником на базе ESP32-CAM и iOS.

## Возможности

- 📸 Захват фото задачи камерой ESP32
- 🤖 Решение через Claude Vision API
- 🔢 Режим обычного калькулятора
- 📱 Управление с iPhone

## Структура проекта

```
smart-calculator/
├── firmware/          # Прошивка ESP32
│   └── smart-calc.ino
├── ios-app/           # iOS приложение
│   └── SmartCalculator/
│       ├── SmartCalculatorApp.swift
│       ├── ContentView.swift
│       ├── CalculatorViewModel.swift
│       ├── NetworkManager.swift
│       └── Info.plist
├── hardware/          # Схемы подключения
│   └── wiring-diagram.md
└── docs/              # Документация
```

## Быстрый старт

### 1. Прошивка ESP32

1. Установите [Arduino IDE](https://www.arduino.cc/en/software)
2. Добавьте поддержку ESP32:
   - Файл → Настройки → Дополнительные ссылки для Менеджера плат:
   - `https://dl.espressif.com/dl/package_esp32_index.json`
3. Установите библиотеки:
   - `TFT_eSPI`
   - `WebServer` (встроена)
4. Выберите плату: `AI Thinker ESP32-CAM`
5. Загрузите прошивку

### 2. Сборка железа

См. [схему подключения](hardware/wiring-diagram.md)

### 3. iOS приложение

1. Откройте `ios-app/SmartCalculator.xcodeproj` в Xcode
2. Добавьте Claude API ключ:
   - В `NetworkManager.swift` или
   - Через переменную окружения `CLAUDE_API_KEY`
3. Соберите и установите на iPhone

## Использование

1. Включите ESP32 — создаст WiFi точку `SmartCalc`
2. Подключитесь iPhone к `SmartCalc` (пароль: `12345678`)
3. Откройте приложение Smart Calculator
4. Нажмите "Фото" — ESP32 захватит изображение
5. AI решит задачу и отобразит результат
6. Нажмите "Отправить" — решение появится на дисплее калькулятора

## Переключение режимов

- Нажмите кнопку на корпусе для переключения между:
  - **AI режим** — решение задач по фото
  - **Калькулятор** — обычные вычисления

## Требования

- ESP32-CAM AI-Thinker
- iPhone с iOS 15+
- Claude API ключ

## Лицензия

MIT
