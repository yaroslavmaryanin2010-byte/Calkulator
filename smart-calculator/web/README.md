# Smart Calculator - Веб-версия

Инструкция по настройке и запуску.

## Структура

```
web/
├── index.html        # Веб-приложение
├── proxy-worker.js   # Прокси для Cloudflare Workers
└── README.md         # Эта инструкция
```

## Шаг 1: Получить API-ключ Gemini

1. Открой https://aistudio.google.com/app/apikey
2. Нажми "Create API Key"
3. Скопируй ключ (начинается с `AIza...`)

## Шаг 2: Создать Cloudflare Worker

1. Открой https://dash.cloudflare.com
2. Зарегистрируйся/войдите
3. Раздел "Workers & Pages" → "Create application" → "Create Worker"
4. Назови его `smart-calc-proxy`
5. Нажми "Deploy"
6. После создания нажми "Edit code"
7. Удали весь код и вставь содержимое `proxy-worker.js`
8. Нажми "Deploy"

## Шаг 3: Добавить API-ключ в Worker

1. В настройках Worker'а → "Variables and Secrets"
2. Добавь переменную:
   - Name: `GEMINI_API_KEY`
   - Value: твой API-ключ из шага 1
3. Нажми "Save and Deploy"

## Шаг 4: Разместить веб-страницу на GitHub Pages

1. Создай репозиторий на GitHub (например, `smart-calculator`)
2. Загрузи `index.html` в корень репозитория
3. Settings → Pages → Source: "Deploy from a branch"
4. Выбери ветку `main` и папку `/ (root)`
5. Нажми "Save"
6. Через минуту сайт будет доступен по адресу:
   `https://твой-логин.github.io/smart-calculator/`

## Шаг 5: Настроить приложение

1. Открой сайт на iPhone
2. Нажми ⚙️ (шестерёнка в углу)
3. Введи URL Worker'а: `https://smart-calc-proxy.твой-логин.workers.dev`
4. Сохрани настройки

## Использование

1. Включи ESP32-CAM
2. Подключись к WiFi "SmartCalc" (пароль: 12345678)
3. Открой веб-приложение
4. Нажми "Сделать фото"
5. AI решит задачу и покажет результат
6. Нажми "Отправить на калькулятор" для вывода на дисплей ESP32

## Добавление на домашний экран (iOS)

Чтобы приложение выглядело как нативное:

1. Открой сайт в Safari
2. Нажми кнопку "Поделиться" (квадрат со стрелкой)
3. Выбери "На экран Домой"
4. Назови "Smart Calculator"
5. Готово!

## Бесплатные лимиты

| Сервис | Лимит |
|--------|-------|
| Gemini API | 15 запросов/день (бесплатно) |
| Cloudflare Workers | 100,000 запросов/день |
| GitHub Pages | 100 GB/месяц |

Этого более чем достаточно для личного использования.
