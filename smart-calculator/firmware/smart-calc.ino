/*
 * Smart Calculator - ESP32-CAM Firmware
 *
 * Функции:
 * - WiFi точка доступа
 * - Захват фото с камеры
 * - HTTP сервер для передачи фото на iPhone
 * - Режим обычного калькулятора
 * - Вывод на TFT дисплей
 */

#include <WiFi.h>
#include <WebServer.h>
#include <esp_camera.h>
#include <SPI.h>
#include <TFT_eSPI.h>

// ========== КОНФИГУРАЦИЯ WIFI ==========
const char* AP_SSID = "SmartCalc";
const char* AP_PASSWORD = "12345678";

// ========== ПИНЫ ESP32-CAM AI-THINKER ==========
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
#define TFT_CS    15
#define TFT_DC    2
#define TFT_RST   4
#define TFT_MOSI  23
#define TFT_SCLK  18

// ========== ПИНЫ КЛАВИАТУРЫ ==========
#define MODE_BUTTON 13  // Кнопка переключения режимов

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
String capturePhoto();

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

  // Обработка клавиатуры калькулятора (TODO)
  // if (currentMode == MODE_CALCULATOR) { ... }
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
  WiFi.softAP(AP_SSID, AP_PASSWORD);

  IPAddress IP = WiFi.softAPIP();
  Serial.print("AP IP address: ");
  Serial.println(IP);

  tft.fillScreen(TFT_BLACK);
  tft.setTextSize(1);
  tft.setCursor(10, 10);
  tft.println("WiFi: SmartCalc");
  tft.setCursor(10, 25);
  tft.print("IP: ");
  tft.println(IP);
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
    return;
  }

  server.sendHeader("Content-Type", "image/jpeg");
  server.sendHeader("Content-Length", String(fb->len));
  server.sendHeader("Connection", "close");

  // Отправка бинарных данных
  WiFiClient client = server.client();
  client.write(fb->buf, fb->len);

  esp_camera_fb_return(fb);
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
  tft.fillScreen(TFT_BLACK);
  tft.setTextSize(2);
  tft.setCursor(10, 10);
  tft.println("CALCULATOR");
  tft.setTextSize(1);
  tft.setCursor(10, 40);
  tft.println("Use keypad");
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
  tft.println("Connect to WiFi:");
  tft.setCursor(5, 95);
  tft.println("SmartCalc");
  tft.setCursor(5, 110);
  tft.println("Pass: 12345678");
}
