/*
 * Smart Calculator - ESP32-CAM Firmware
 *
 * НОВАЯ ЛОГИКА:
 * - Кнопка на калькуляторе инициирует фото
 * - ESP32 делает фото и отправляет на iPhone
 * - iPhone передаёт в AI и возвращает решение
 * - Решение отображается на TFT дисплее
 *
 * Железо: ESP32-CAM AI-Thinker + TFT ST7735
 */

#include <WiFi.h>
#include <WebServer.h>
#include <HTTPClient.h>
#include <esp_camera.h>
#include <SPI.h>
#include <TFT_eSPI.h>

// ========== КОНФИГУРАЦИЯ WIFI ==========
const char* AP_SSID = "SmartCalc";
const char* AP_PASSWORD = "12345678";

// ========== КНОПКИ ==========
#define CAPTURE_BUTTON 12   // Кнопка фото (основная)
#define MODE_BUTTON 33      // Кнопка переключения режимов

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

// iPhone endpoint (будет обновлён при подключении)
String iphoneIP = "";
String proxyURL = "";  // URL прокси для Gemini

// Состояние захвата
bool isCapturing = false;
unsigned long captureStartTime = 0;
String capturedImageBase64 = "";

// ========== ПРОТОТИПЫ ФУНКЦИЙ ==========
void initCamera();
void initDisplay();
void initWiFi();
void initWebServer();
void handleCapture();
void handleSolution();
void handleStatus();
void handleConfig();
void displayCalculator();
void displayAI();
void displayWaiting();
void displayCapturing();
void displaySending();
void processCalculatorKey(char key);
void updateCalculatorDisplay();
void captureAndSendToAI();
String encodeImageToBase64(camera_fb_t* fb);

// ========== SETUP ==========
void setup() {
  Serial.begin(115200);
  Serial.println("Smart Calculator starting...");

  // Инициализация кнопок
  pinMode(CAPTURE_BUTTON, INPUT_PULLUP);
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

  // Кнопка переключения режима
  static bool lastModeButtonState = HIGH;
  bool modeButtonState = digitalRead(MODE_BUTTON);

  if (lastModeButtonState == HIGH && modeButtonState == LOW) {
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
  lastModeButtonState = modeButtonState;

  // Кнопка захвата фото (только в AI режиме)
  if (currentMode == MODE_AI && !isCapturing) {
    static bool lastCaptureButtonState = HIGH;
    bool captureButtonState = digitalRead(CAPTURE_BUTTON);

    if (lastCaptureButtonState == HIGH && captureButtonState == LOW) {
      Serial.println("Capture button pressed!");
      captureAndSendToAI();
      delay(300); // Debounce
    }
    lastCaptureButtonState = captureButtonState;
  }

  // Обработка клавиатуры калькулятора
  if (currentMode == MODE_CALCULATOR) {
    char key = readKeypad();
    if (key != 0) {
      processCalculatorKey(key);
      delay(200);
    }
  }
}

// ========== ЧТЕНИЕ МАТРИЧНОЙ КЛАВИАТУРЫ ==========
char readKeypad() {
  if (Serial.available()) {
    char c = Serial.read();
    if ((c >= '0' && c <= '9') || c == '+' || c == '-' ||
        c == '*' || c == '/' || c == '=' || c == 'C' || c == 'c' || c == '.') {
      if (c == 'c') c = 'C';
      return c;
    }
  }
  return 0;
}

// ========== ОСНОВНАЯ ФУНКЦИЯ: ЗАХВАТ И ОТПРАВКА В AI ==========
void captureAndSendToAI() {
  if (proxyURL.isEmpty()) {
    tft.fillScreen(TFT_BLACK);
    tft.setTextColor(TFT_RED, TFT_BLACK);
    tft.setCursor(5, 50);
    tft.print("No proxy URL!");
    tft.setCursor(5, 70);
    tft.print("Configure in app");
    delay(2000);
    displayWaiting();
    return;
  }

  isCapturing = true;
  displayCapturing();

  // 1. Захват фото
  Serial.println("Capturing photo...");
  camera_fb_t* fb = esp_camera_fb_get();

  if (!fb) {
    Serial.println("Camera capture failed");
    tft.fillScreen(TFT_BLACK);
    tft.setTextColor(TFT_RED, TFT_BLACK);
    tft.setCursor(5, 50);
    tft.print("Camera error!");
    isCapturing = false;
    delay(2000);
    displayWaiting();
    return;
  }

  Serial.printf("Photo captured: %d bytes\n", fb->len);

  // 2. Конвертация в base64
  Serial.println("Encoding to base64...");
  capturedImageBase64 = encodeImageToBase64(fb);
  esp_camera_fb_return(fb);

  if (capturedImageBase64.isEmpty()) {
    Serial.println("Base64 encoding failed");
    tft.fillScreen(TFT_BLACK);
    tft.setTextColor(TFT_RED, TFT_BLACK);
    tft.setCursor(5, 50);
    tft.print("Encoding error!");
    isCapturing = false;
    delay(2000);
    displayWaiting();
    return;
  }

  Serial.printf("Base64 size: %d bytes\n", capturedImageBase64.length());

  // 3. Отправка на iPhone -> прокси -> Gemini
  displaySending();
  Serial.println("Sending to AI...");

  // Ищем подключенный iPhone в сети
  if (iphoneIP.isEmpty()) {
    // iPhone должен быть подключен к нашей точке доступа
    // Получаем список клиентов WiFi AP
    wifi_sta_list_t stationList;
    tcpip_adapter_sta_list_t adapterList;

    esp_wifi_ap_get_sta_list(&stationList);
    tcpip_adapter_get_sta_list(&stationList, &adapterList);

    if (adapterList.num > 0) {
      // Берём первый подключенный клиент (iPhone)
      struct in_addr ip = adapterList.sta[0].ip;
      iphoneIP = inet_ntoa(ip);
      Serial.printf("Found iPhone at: %s\n", iphoneIP.c_str());
    }
  }

  // Если iPhone не найден, пробуем отправить напрямую на прокси
  // (iPhone в этом случае не нужен - ESP32 сам отправляет)
  sendDirectlyToProxy();

  isCapturing = false;
}

// ========== ПРЯМАЯ ОТПРАВКА В ПРОКСИ (БЕЗ IPHONE) ==========
void sendDirectlyToProxy() {
  // Внимание: ESP32 должен быть подключен к WiFi с интернетом!
  // В режиме AP (точка доступа) интернета нет.
  // Поэтому используем iPhone как прокси.

  // Альтернатива: ESP32 подключается к WiFi с интернетом
  // и отправляет напрямую. Но тогда iPhone не в сети ESP32.

  // Для текущей архитектуры:
  // iPhone подписался на /capture_event и ждёт
  // ESP32 сохраняет фото и уведомляет iPhone
  // iPhone забирает фото и отправляет в AI

  Serial.println("Photo ready for iPhone pickup");
  tft.fillScreen(TFT_BLACK);
  tft.setTextColor(TFT_GREEN, TFT_BLACK);
  tft.setCursor(5, 5);
  tft.println("Photo captured!");
  tft.setTextColor(TFT_WHITE, TFT_BLACK);
  tft.setCursor(5, 30);
  tft.println("Waiting for");
  tft.setCursor(5, 45);
  tft.println("iPhone...");

  // Фото будет забрано через /get_capture endpoint
}

// ========== BASE64 КОДИРОВАНИЕ ==========
String encodeImageToBase64(camera_fb_t* fb) {
  static const char* base64_chars =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

  String result = "";
  result.reserve(4 * ((fb->len + 2) / 3));

  size_t i = 0;
  uint8_t* data = fb->buf;

  while (i < fb->len) {
    uint32_t octet_a = i < fb->len ? data[i++] : 0;
    uint32_t octet_b = i < fb->len ? data[i++] : 0;
    uint32_t octet_c = i < fb->len ? data[i++] : 0;

    uint32_t triple = (octet_a << 16) + (octet_b << 8) + octet_c;

    result += base64_chars[(triple >> 18) & 0x3F];
    result += base64_chars[(triple >> 12) & 0x3F];
    result += base64_chars[(triple >> 6) & 0x3F];
    result += base64_chars[triple & 0x3F];
  }

  // Добавляем padding
  int mod = fb->len % 3;
  if (mod == 1) {
    result[result.length() - 1] = '=';
    result[result.length() - 2] = '=';
  } else if (mod == 2) {
    result[result.length() - 1] = '=';
  }

  return result;
}

// ========== ЛОГИКА КАЛЬКУЛЯТОРА ==========
void processCalculatorKey(char key) {
  if (key >= '0' && key <= '9') {
    if (calcNewNumber) {
      calcDisplay = String(key);
      calcNewNumber = false;
    } else {
      if (calcDisplay.length() < 12) {
        calcDisplay += key;
      }
    }
  } else if (key == '.') {
    if (calcNewNumber) {
      calcDisplay = "0.";
      calcNewNumber = false;
    } else if (calcDisplay.indexOf('.') == -1) {
      calcDisplay += ".";
    }
  } else if (key == 'C') {
    calcDisplay = "0";
    calcMemory = "";
    calcResult = 0;
    calcOperation = 0;
    calcNewNumber = true;
  } else if (key == '+' || key == '-' || key == '*' || key == '/') {
    if (calcOperation != 0 && !calcNewNumber) {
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
      calcDisplay.trim();
    } else {
      calcResult = calcDisplay.toDouble();
    }
    calcOperation = key;
    calcMemory = String(calcResult, 0) + " " + String(key);
    calcNewNumber = true;
  } else if (key == '=') {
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

  tft.setTextSize(1);
  tft.setTextColor(TFT_CYAN, TFT_BLACK);
  tft.setCursor(5, 5);
  tft.print("CALCULATOR");

  if (calcMemory.length() > 0) {
    tft.setTextColor(TFT_YELLOW, TFT_BLACK);
    tft.setCursor(5, 25);
    tft.print(calcMemory);
  }

  tft.setTextSize(2);
  tft.setTextColor(TFT_WHITE, TFT_BLACK);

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

  config.frame_size = FRAMESIZE_VGA;
  config.jpeg_quality = 10;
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
    return;
  }

  Serial.println("Camera initialized");
}

// ========== ИНИЦИАЛИЗАЦИЯ ДИСПЛЕЯ ==========
void initDisplay() {
  tft.init();
  tft.setRotation(1);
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
  // Статус устройства
  server.on("/status", HTTP_GET, handleStatus);

  // Конфигурация (iPhone отправляет URL прокси)
  server.on("/config", HTTP_POST, handleConfig);

  // Получить захваченное фото (iPhone забирает)
  server.on("/get_capture", HTTP_GET, []() {
    if (capturedImageBase64.isEmpty()) {
      server.send(404, "application/json", "{\"error\":\"No photo captured\"}");
      return;
    }

    String json = "{\"image\":\"" + capturedImageBase64 + "\"}";
    server.send(200, "application/json", json);

    // Очищаем после отправки
    capturedImageBase64 = "";
  });

  // Получить решение от iPhone
  server.on("/solution", HTTP_POST, handleSolution);

  // Проверка готовности фото
  server.on("/capture_ready", HTTP_GET, []() {
    String json = "{\"ready\":" + String(capturedImageBase64.isEmpty() ? "false" : "true") + "}";
    server.send(200, "application/json", json);
  });

  // Старый endpoint для совместимости
  server.on("/capture", HTTP_GET, handleCapture);

  server.begin();
  Serial.println("HTTP server started");
}

// ========== ОБРАБОТЧИКИ HTTP ==========

void handleStatus() {
  String json = "{\"mode\":\"" + String(currentMode == MODE_CALCULATOR ? "calc" : "ai") +
                "\",\"solution\":\"" + lastSolution + "\"" +
                ",\"capture_ready\":" + String(capturedImageBase64.isEmpty() ? "false" : "true") +
                ",\"proxy_configured\":" + String(proxyURL.isEmpty() ? "false" : "true") + "}";
  server.send(200, "application/json", json);
}

void handleConfig() {
  if (server.hasArg("plain")) {
    String body = server.arg("plain");

    // Парсим JSON вручную (можно использовать ArduinoJson)
    int proxyIndex = body.indexOf("\"proxy_url\"");
    if (proxyIndex != -1) {
      int startQuote = body.indexOf("\"", proxyIndex + 12);
      int endQuote = body.indexOf("\"", startQuote + 1);
      if (startQuote != -1 && endQuote != -1) {
        proxyURL = body.substring(startQuote + 1, endQuote);
        Serial.println("Proxy URL configured: " + proxyURL);
      }
    }

    server.send(200, "application/json", "{\"status\":\"ok\"}");
  } else {
    server.send(400, "text/plain", "No data");
  }
}

void handleCapture() {
  // Старый метод - для веб-интерфейса
  camera_fb_t* fb = esp_camera_fb_get();

  if (!fb) {
    server.send(500, "text/plain", "Camera capture failed");
    return;
  }

  server.sendHeader("Content-Type", "image/jpeg");
  server.sendHeader("Content-Length", String(fb->len));
  server.sendHeader("Connection", "close");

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
  updateCalculatorDisplay();
}

void displayAI() {
  tft.fillScreen(TFT_BLACK);
  tft.setTextSize(1);
  tft.setTextColor(TFT_GREEN, TFT_BLACK);
  tft.setCursor(5, 5);
  tft.println("AI SOLUTION:");

  tft.setTextColor(TFT_WHITE, TFT_BLACK);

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

      if (y > 150) break;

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
  tft.setCursor(5, 25);
  tft.println("Press button to");
  tft.setCursor(5, 40);
  tft.println("capture photo");

  tft.setTextColor(TFT_YELLOW, TFT_BLACK);
  tft.setCursor(5, 70);
  tft.println("WiFi: SmartCalc");
  tft.setCursor(5, 85);
  tft.println("Pass: 12345678");
  tft.setCursor(5, 105);
  tft.print("IP: ");
  tft.println(WiFi.softAPIP());

  if (proxyURL.isEmpty()) {
    tft.setTextColor(TFT_RED, TFT_BLACK);
    tft.setCursor(5, 125);
    tft.println("Config needed!");
  } else {
    tft.setTextColor(TFT_GREEN, TFT_BLACK);
    tft.setCursor(5, 125);
    tft.println("Ready!");
  }
}

void displayCapturing() {
  tft.fillScreen(TFT_BLACK);
  tft.setTextSize(2);
  tft.setTextColor(TFT_YELLOW, TFT_BLACK);
  tft.setCursor(30, 50);
  tft.println("CAPTURING...");
  tft.setTextSize(1);
  tft.setTextColor(TFT_WHITE, TFT_BLACK);
  tft.setCursor(40, 80);
  tft.println("Please wait");
}

void displaySending() {
  tft.fillScreen(TFT_BLACK);
  tft.setTextSize(2);
  tft.setTextColor(TFT_BLUE, TFT_BLACK);
  tft.setCursor(20, 50);
  tft.println("SENDING...");
  tft.setTextSize(1);
  tft.setTextColor(TFT_WHITE, TFT_BLACK);
  tft.setCursor(25, 80);
  tft.println("AI is thinking");
}
