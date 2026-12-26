/*
 * Smart Calculator - ESP32-CAM Firmware
 *
 * Функции:
 * - WiFi точка доступа "SmartCalc"
 * - Захват фото с камеры
 * - HTTP сервер для передачи фото на iPhone
 * - Режим обычного калькулятора с матричной клавиатурой
 * - Вывод на TFT дисплей ST7735
 *
 * ВАЖНО: Используется ESP32-CAM AI-Thinker
 * Дисплей подключается через SPI с учетом занятых пинов камеры
 */

#include <WiFi.h>
#include <WebServer.h>
#include <esp_camera.h>
#include <SPI.h>
#include <TFT_eSPI.h>

// ========== КОНФИГУРАЦИЯ WIFI ==========
// ESP32 всегда создаёт точку доступа для подключения iPhone
const char* AP_SSID = "SmartCalc";
const char* AP_PASSWORD = "12345678";

// ========== ПИНЫ ESP32-CAM AI-THINKER ==========
// Камера использует фиксированные пины - не менять!
#define PWDN_GPIO_NUM     32
#define RESET_GPIO_NUM    -1
#define XCLK_GPIO_NUM      0
#define SIOD_GPIO_NUM     26
#define SIOC_GPIO_NUM     27

#define Y9_GPIO_NUM       35
#define Y8_GPIO_NUM       34
#define Y7_GPIO_NUM       39
#define Y6_GPIO_NUM       36
#define Y5_GPIO_NUM       21
#define Y4_GPIO_NUM       19
#define Y3_GPIO_NUM       18
#define Y2_GPIO_NUM        5
#define VSYNC_GPIO_NUM    25
#define HREF_GPIO_NUM     23
#define PCLK_GPIO_NUM     22

// ========== ПИНЫ ДИСПЛЕЯ TFT ST7735 ==========
// Используем свободные пины ESP32-CAM:
// GPIO 12, 14 - свободны (HSPI)
// GPIO 15 - свободен (можно использовать с осторожностью)
// GPIO 13 - свободен
//
// ВНИМАНИЕ: Настройте TFT_eSPI User_Setup.h:
// #define TFT_MISO 12
// #define TFT_MOSI 13
// #define TFT_SCLK 14
// #define TFT_CS   15
// #define TFT_DC   2
// #define TFT_RST  4

// ========== ПИНЫ МАТРИЧНОЙ КЛАВИАТУРЫ 4x4 ==========
// Используем свободные пины (не занятые камерой и SPI)
#define KEYPAD_R1 33   // Строки
#define KEYPAD_R2 32   // (32 занят PWDN, используем альтернативы)
// Альтернатива: использовать GPIO 0, 2 (с осторожностью)
// Для упрощения используем одну кнопку режима

#define MODE_BUTTON 12  // Кнопка переключения режимов

// ========== ГЛОБАЛЬНЫЕ ПЕРЕМЕННЫЕ ==========
WebServer server(80);
TFT_eSPI tft = TFT_eSPI();

enum Mode {
  MODE_CALCULATOR,
  MODE_AI
};

Mode currentMode = MODE_AI;
String lastSolution = "";
bool newSolutionAvailable = false;

// Состояние калькулятора
String calcDisplay = "0";
String calcMemory = "";
double calcResult = 0;
bool calcNewNumber = true;
char calcOperation = 0;

// ========== ПРОТОТИПЫ ФУНКЦИЙ ==========
void initCamera();
void initDisplay();
void initWiFi();
void initWebServer();
void handleCapture();
void handleSolution();
void handleRoot();
void displayCalculator();
void displayAI();
void displayWaiting();
void processCalculatorKey(char key);
void updateCalculatorDisplay();

// ========== SETUP ==========
void setup() {
  Serial.begin(115200);
  Serial.println("Smart Calculator starting...");

  // Инициализация кнопки режима
  pinMode(MODE_BUTTON, INPUT_PULLUP);

  initDisplay();
  initCamera();
  initWiFi();
  initWebServer();

  Serial.println("Ready!");
  displayWaiting();
}

// ========== MAIN LOOP ==========
void loop() {
  server.handleClient();

  // Проверка переключения режима
  static bool lastButtonState = HIGH;
  bool buttonState = digitalRead(MODE_BUTTON);

  if (lastButtonState == HIGH && buttonState == LOW) {
    currentMode = (currentMode == MODE_CALCULATOR) ? MODE_AI : MODE_CALCULATOR;

    if (currentMode == MODE_CALCULATOR) {
      calcDisplay = "0";
      calcNewNumber = true;
      displayCalculator();
    } else {
      if (newSolutionAvailable) {
        displayAI();
      } else {
        displayWaiting();
      }
    }
    delay(300); // Debounce
  }
  lastButtonState = buttonState;

  // Обработка клавиатуры калькулятора
  if (currentMode == MODE_CALCULATOR) {
    char key = readKeypad();
    if (key != 0) {
      processCalculatorKey(key);
      delay(200); // Debounce
    }
  }
}

// ========== ЧТЕНИЕ МАТРИЧНОЙ КЛАВИАТУРЫ ==========
// Для полноценной клавиатуры 4x4 подключите к GPIO 33,32,13,12 (строки) и 14,15,2,4 (столбцы)
// Здесь упрощённая версия с Serial вводом для тестирования

char readKeypad() {
  // Проверяем Serial ввод для тестирования
  if (Serial.available()) {
    char c = Serial.read();
    // Принимаем цифры, операции, = и C
    if ((c >= '0' && c <= '9') || c == '+' || c == '-' ||
        c == '*' || c == '/' || c == '=' || c == 'C' || c == 'c' || c == '.') {
      if (c == 'c') c = 'C';
      return c;
    }
  }

  // TODO: Добавьте чтение реальной клавиатуры при наличии
  // Пример для матричной клавиатуры 4x4:
  /*
  for (int r = 0; r < 4; r++) {
    digitalWrite(rowPins[r], LOW);
    for (int c = 0; c < 4; c++) {
      if (digitalRead(colPins[c]) == LOW) {
        digitalWrite(rowPins[r], HIGH);
        return keymap[r][c];
      }
    }
    digitalWrite(rowPins[r], HIGH);
  }
  */

  return 0;
}

// ========== ЛОГИКА КАЛЬКУЛЯТОРА ==========
void processCalculatorKey(char key) {
  if (key >= '0' && key <= '9') {
    // Ввод цифры
    if (calcNewNumber) {
      calcDisplay = String(key);
      calcNewNumber = false;
    } else {
      if (calcDisplay.length() < 12) {
        calcDisplay += key;
      }
    }
  } else if (key == '.') {
    // Десятичная точка
    if (calcNewNumber) {
      calcDisplay = "0.";
      calcNewNumber = false;
    } else if (calcDisplay.indexOf('.') == -1) {
      calcDisplay += ".";
    }
  } else if (key == 'C') {
    // Очистка
    calcDisplay = "0";
    calcMemory = "";
    calcResult = 0;
    calcOperation = 0;
    calcNewNumber = true;
  } else if (key == '+' || key == '-' || key == '*' || key == '/') {
    // Операция
    if (calcOperation != 0 && !calcNewNumber) {
      // Выполняем предыдущую операцию
      double current = calcDisplay.toDouble();
      switch (calcOperation) {
        case '+': calcResult += current; break;
        case '-': calcResult -= current; break;
        case '*': calcResult *= current; break;
        case '/':
          if (current != 0) calcResult /= current;
          else calcDisplay = "Error";
          break;
      }
      calcDisplay = String(calcResult, 8);
      // Убираем лишние нули
      calcDisplay.trim();
    } else {
      calcResult = calcDisplay.toDouble();
    }
    calcOperation = key;
    calcMemory = String(calcResult, 0) + " " + String(key);
    calcNewNumber = true;
  } else if (key == '=') {
    // Равно
    if (calcOperation != 0) {
      double current = calcDisplay.toDouble();
      switch (calcOperation) {
        case '+': calcResult += current; break;
        case '-': calcResult -= current; break;
        case '*': calcResult *= current; break;
        case '/':
          if (current != 0) calcResult /= current;
          else { calcDisplay = "Error"; calcOperation = 0; return; }
          break;
      }
      calcDisplay = String(calcResult, 8);
      // Форматируем вывод
      if (calcDisplay.length() > 12) {
        calcDisplay = String(calcResult, 6);
      }
    }
    calcOperation = 0;
    calcMemory = "";
    calcNewNumber = true;
  }

  updateCalculatorDisplay();
}

void updateCalculatorDisplay() {
  tft.fillScreen(TFT_BLACK);

  // Заголовок
  tft.setTextSize(1);
  tft.setTextColor(TFT_CYAN, TFT_BLACK);
  tft.setCursor(5, 5);
  tft.print("CALCULATOR");

  // Память/операция
  if (calcMemory.length() > 0) {
    tft.setTextColor(TFT_YELLOW, TFT_BLACK);
    tft.setCursor(5, 25);
    tft.print(calcMemory);
  }

  // Основной дисплей
  tft.setTextSize(2);
  tft.setTextColor(TFT_WHITE, TFT_BLACK);
  tft.setCursor(5, 50);

  // Выравнивание по правому краю
  String displayText = calcDisplay;
  if (displayText.length() > 10) {
    displayText = displayText.substring(0, 10);
  }
  int xPos = 150 - (displayText.length() * 12);
  tft.setCursor(xPos, 50);
  tft.print(displayText);
}

// ========== ИНИЦИАЛИЗАЦИЯ КАМЕРЫ ==========
void initCamera() {
  camera_config_t config;
  config.ledc_channel = LEDC_CHANNEL_0;
  config.ledc_timer = LEDC_TIMER_0;
  config.pin_d0 = Y2_GPIO_NUM;
  config.pin_d1 = Y3_GPIO_NUM;
  config.pin_d2 = Y4_GPIO_NUM;
  config.pin_d3 = Y5_GPIO_NUM;
  config.pin_d4 = Y6_GPIO_NUM;
  config.pin_d5 = Y7_GPIO_NUM;
  config.pin_d6 = Y8_GPIO_NUM;
  config.pin_d7 = Y9_GPIO_NUM;
  config.pin_xclk = XCLK_GPIO_NUM;
  config.pin_pclk = PCLK_GPIO_NUM;
  config.pin_vsync = VSYNC_GPIO_NUM;
  config.pin_href = HREF_GPIO_NUM;
  config.pin_sscb_sda = SIOD_GPIO_NUM;
  config.pin_sscb_scl = SIOC_GPIO_NUM;
  config.pin_pwdn = PWDN_GPIO_NUM;
  config.pin_reset = RESET_GPIO_NUM;
  config.xclk_freq_hz = 20000000;
  config.pixel_format = PIXFORMAT_JPEG;

  // Качество и размер
  config.frame_size = FRAMESIZE_VGA;  // 640x480
  config.jpeg_quality = 10;           // 0-63, меньше = лучше
  config.fb_count = 2;

  esp_err_t err = esp_camera_init(&config);
  if (err != ESP_OK) {
    Serial.printf("Camera init failed: 0x%x", err);
    tft.fillScreen(TFT_BLACK);
    tft.setTextColor(TFT_RED, TFT_BLACK);
    tft.setCursor(5, 50);
    tft.print("Camera Error!");
    tft.setCursor(5, 70);
    tft.printf("Code: 0x%x", err);
    // Продолжаем работу без камеры
    return;
  }

  Serial.println("Camera initialized");
}

// ========== ИНИЦИАЛИЗАЦИЯ ДИСПЛЕЯ ==========
void initDisplay() {
  tft.init();
  tft.setRotation(1);  // Горизонтальная ориентация
  tft.fillScreen(TFT_BLACK);
  tft.setTextColor(TFT_WHITE, TFT_BLACK);
  tft.setTextSize(2);

  tft.setCursor(10, 50);
  tft.println("Smart Calculator");
  tft.setTextSize(1);
  tft.setCursor(10, 80);
  tft.println("Initializing...");

  delay(1000);
}

// ========== ИНИЦИАЛИЗАЦИЯ WIFI ==========
void initWiFi() {
  // Создаём точку доступа для подключения iPhone
  tft.fillScreen(TFT_BLACK);
  tft.setTextSize(1);
  tft.setCursor(10, 10);
  tft.println("Creating WiFi AP...");
  tft.setCursor(10, 30);
  tft.print("SSID: ");
  tft.println(AP_SSID);
  tft.setCursor(10, 45);
  tft.print("Pass: ");
  tft.println(AP_PASSWORD);

  Serial.println("Starting Access Point...");
  Serial.printf("SSID: %s\n", AP_SSID);
  Serial.printf("Password: %s\n", AP_PASSWORD);

  WiFi.softAP(AP_SSID, AP_PASSWORD);

  IPAddress IP = WiFi.softAPIP();
  Serial.print("AP IP address: ");
  Serial.println(IP);

  tft.setCursor(10, 70);
  tft.print("IP: ");
  tft.println(IP);
  tft.setTextColor(TFT_GREEN, TFT_BLACK);
  tft.setCursor(10, 100);
  tft.println("Ready!");

  delay(2000);
}

// ========== ИНИЦИАЛИЗАЦИЯ HTTP СЕРВЕРА ==========
void initWebServer() {
  // Главная страница - информация
  server.on("/", HTTP_GET, handleRoot);

  // Получить фото с камеры
  server.on("/capture", HTTP_GET, handleCapture);

  // Получить решение от iPhone
  server.on("/solution", HTTP_POST, handleSolution);

  // Статус устройства
  server.on("/status", HTTP_GET, []() {
    String json = "{\"mode\":\"" + String(currentMode == MODE_CALCULATOR ? "calc" : "ai") +
                  "\",\"solution\":\"" + lastSolution + "\"}";
    server.send(200, "application/json", json);
  });

  server.begin();
  Serial.println("HTTP server started");
}

// ========== ОБРАБОТЧИКИ HTTP ==========

void handleRoot() {
  String html = R"(
<!DOCTYPE html>
<html>
<head>
  <title>Smart Calculator</title>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <style>
    body { font-family: Arial; margin: 20px; background: #1a1a2e; color: white; }
    .btn { padding: 15px 30px; font-size: 18px; margin: 10px;
           background: #4CAF50; color: white; border: none; border-radius: 8px; }
    .capture { background: #2196F3; }
    img { max-width: 100%; border-radius: 8px; }
    #photo { display: none; }
  </style>
</head>
<body>
  <h1>Smart Calculator</h1>
  <p>ESP32-CAM Control Panel</p>
  <button class="btn capture" onclick="capture()">Capture Photo</button>
  <div id="photo"><img id="img"></div>
  <script>
    function capture() {
      document.getElementById('img').src = '/capture?' + Date.now();
      document.getElementById('photo').style.display = 'block';
    }
  </script>
</body>
</html>
)";
  server.send(200, "text/html", html);
}

void handleCapture() {
  camera_fb_t* fb = esp_camera_fb_get();

  if (!fb) {
    server.send(500, "text/plain", "Camera capture failed");
    Serial.println("Camera capture failed");
    return;
  }

  server.sendHeader("Content-Type", "image/jpeg");
  server.sendHeader("Content-Length", String(fb->len));
  server.sendHeader("Connection", "close");

  // Отправка бинарных данных
  WiFiClient client = server.client();
  client.write(fb->buf, fb->len);

  esp_camera_fb_return(fb);
  Serial.println("Photo captured and sent");
}

void handleSolution() {
  if (server.hasArg("plain")) {
    lastSolution = server.arg("plain");
    newSolutionAvailable = true;

    if (currentMode == MODE_AI) {
      displayAI();
    }

    server.send(200, "text/plain", "OK");
    Serial.println("Received solution: " + lastSolution);
  } else {
    server.send(400, "text/plain", "No data");
  }
}

// ========== ФУНКЦИИ ДИСПЛЕЯ ==========

void displayCalculator() {
  updateCalculatorDisplay();
}

void displayAI() {
  tft.fillScreen(TFT_BLACK);
  tft.setTextSize(1);
  tft.setTextColor(TFT_GREEN, TFT_BLACK);
  tft.setCursor(5, 5);
  tft.println("AI SOLUTION:");

  tft.setTextColor(TFT_WHITE, TFT_BLACK);

  // Разбиваем текст на строки для дисплея
  int y = 25;
  int lineHeight = 12;
  String line = "";

  for (int i = 0; i < lastSolution.length(); i++) {
    char c = lastSolution[i];

    if (c == '\n' || line.length() > 20) {
      tft.setCursor(5, y);
      tft.print(line);
      y += lineHeight;
      line = "";

      if (y > 150) break; // Не выходим за экран

      if (c == '\n') continue;
    }
    line += c;
  }

  if (line.length() > 0 && y <= 150) {
    tft.setCursor(5, y);
    tft.print(line);
  }
}

void displayWaiting() {
  tft.fillScreen(TFT_BLACK);
  tft.setTextSize(1);
  tft.setTextColor(TFT_CYAN, TFT_BLACK);
  tft.setCursor(5, 5);
  tft.println("AI MODE");

  tft.setTextColor(TFT_WHITE, TFT_BLACK);
  tft.setCursor(5, 30);
  tft.println("Waiting for");
  tft.setCursor(5, 45);
  tft.println("photo capture...");

  tft.setTextColor(TFT_YELLOW, TFT_BLACK);
  tft.setCursor(5, 80);
  tft.println("WiFi: SmartCalc");
  tft.setCursor(5, 95);
  tft.println("Pass: 12345678");
  tft.setCursor(5, 115);
  tft.print("IP: ");
  tft.println(WiFi.softAPIP());
}
