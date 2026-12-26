# Smart Calculator

Калькулятор с AI-помощником на базе ESP32-CAM и iOS.

## Возможности

- 📸 Захват фото задачи камерой ESP32
- 🤖 Решение через Gemini Vision API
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
└── web/               # Веб-интерфейс и прокси
    ├── index.html
    ├── proxy-worker.js
    └── wrangler.toml
```

## Быстрый старт

### 1. Прошивка ESP32

1. Установите [Arduino IDE](https://www.arduino.cc/en/software)
2. Добавьте поддержку ESP32:
   - Файл → Настройки → Дополнительные ссылки для Менеджера плат:
   - `https://dl.espressif.com/dl/package_esp32_index.json`
3. Установите библиотеки:
   - `TFT_eSPI` (через Менеджер библиотек)
   - `WebServer` (встроена)
   - `esp_camera` (встроена)
4. Выберите плату: `AI Thinker ESP32-CAM`
5. Настройте TFT_eSPI:
   - Найдите файл `User_Setup.h` в папке библиотеки TFT_eSPI
   - Укажите пины согласно схеме подключения (см. wiring-diagram.md)
6. Загрузите прошивку

### 2. Развертывание прокси

1. Установите [Wrangler](https://developers.cloudflare.com/workers/wrangler/):
   ```bash
   npm install -g wrangler
   ```
2. Авторизуйтесь:
   ```bash
   wrangler login
   ```
3. Создайте Worker:
   ```bash
   cd web
   wrangler deploy
   ```
4. Добавьте API ключ Gemini:
   ```bash
   wrangler secret put GEMINI_API_KEY
   ```
5. Получите URL вашего Worker'а (например: `https://smart-calc-proxy.ваш-аккаунт.workers.dev`)

### 3. iOS приложение

1. Создайте новый проект в Xcode:
   - File → New → Project
   - Выберите iOS → App
   - Имя: SmartCalculator
   - Interface: SwiftUI
   - Language: Swift
2. Скопируйте файлы из папки `ios-app/SmartCalculator/` в проект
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
  - **Калькулятор** — обычные вычисления (ввод через Serial Monitor или клавиатуру)

## Требования

### Железо
- ESP32-CAM AI-Thinker
- TFT дисплей ST7735 (160x128)
- Кнопка для переключения режимов
- Опционально: матричная клавиатура 4x4

### Программное обеспечение
- iPhone с iOS 15+
- Gemini API ключ (получите на [Google AI Studio](https://aistudio.google.com/))

### Сервисы
- Cloudflare Workers аккаунт (бесплатный тариф подходит)

## Настройка

### В iOS приложении
- IP адрес ESP32 (по умолчанию: `192.168.4.1`)
- URL прокси-сервера (из шага 2)

### В прошивке
- SSID и пароль точки доступа (при необходимости измените в начале файла)

## Лицензия

MIT
