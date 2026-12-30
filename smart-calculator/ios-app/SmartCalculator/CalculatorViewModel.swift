// CalculatorViewModel.swift
// Новая логика: iPhone слушает ESP32 и передаёт данные в AI

import SwiftUI
import UIKit

class CalculatorViewModel: ObservableObject {
    // MARK: - Published Properties
    @Published var isConnected = false
    @Published var capturedImage: UIImage?
    @Published var solution: String?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var discoveredDevices: [ESP32Device] = []
    @Published var isScanning = false
    @Published var selectedDevice: ESP32Device? {
        didSet {
            if let device = selectedDevice {
                checkConnection()
                configureESP32Proxy()
            }
        }
    }

    // MARK: - Status
    @Published var statusMessage: String = "Ожидание фото с калькулятора..."
    @Published var isWaitingForPhoto: Bool = true

    // MARK: - Network Manager
    private let networkManager = NetworkManager()

    init() {
        networkManager.loadSavedDevice()
        selectedDevice = networkManager.selectedDevice
        checkConnection()
    }

    // MARK: - Device Discovery

    func scanForDevices() {
        isScanning = true
        discoveredDevices = []

        networkManager.scanNetwork { [weak self] devices in
            DispatchQueue.main.async {
                self?.discoveredDevices = devices
                self?.isScanning = false
            }
        }
    }

    func selectDevice(_ device: ESP32Device) {
        selectedDevice = device
        networkManager.setSelectedDevice(device)
        isConnected = true
    }

    // MARK: - Connection

    func checkConnection() {
        guard selectedDevice != nil else {
            isConnected = false
            return
        }

        networkManager.checkESP32Connection { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.isConnected = true
                    self?.startListeningForPhoto()
                case .failure:
                    self?.isConnected = false
                }
            }
        }
    }

    // MARK: - Configuration

    private func configureESP32Proxy() {
        guard let proxyURL = UserDefaults.standard.string(forKey: "geminiProxyURL"),
              !proxyURL.isEmpty else {
            return
        }

        networkManager.configureESP32(proxyURL: proxyURL) { result in
            switch result {
            case .success:
                print("ESP32 configured with proxy URL")
            case .failure(let error):
                print("Failed to configure ESP32: \(error)")
            }
        }
    }

    // MARK: - Listening for Photo from ESP32

    /// Запуск прослушивания - ESP32 сам сделает фото и мы получим уведомление
    func startListeningForPhoto() {
        guard isConnected else { return }

        statusMessage = "Готов к приёму фото. Нажмите кнопку на калькуляторе."
        isWaitingForPhoto = true

        networkManager.startPollingForCapture(
            onPhotoReady: { [weak self] base64Image in
                self?.handlePhotoReceived(base64Image: base64Image)
            },
            onError: { [weak self] error in
                self?.errorMessage = error
            }
        )
    }

    func stopListening() {
        networkManager.stopPolling()
    }

    // MARK: - Photo Received from ESP32

    private func handlePhotoReceived(base64Image: String) {
        DispatchQueue.main.async {
            self.isWaitingForPhoto = false
            self.isLoading = true
            self.statusMessage = "Получено фото, отправка в AI..."
        }

        // Декодируем base64 для отображения
        if let data = Data(base64Encoded: base64Image),
           let image = UIImage(data: data) {
            DispatchQueue.main.async {
                self.capturedImage = image
            }
        }

        // Отправляем в AI
        networkManager.sendBase64ToGemini(base64Image) { [weak self] result in
            DispatchQueue.main.async {
                self?.isLoading = false

                switch result {
                case .success(let solution):
                    self?.solution = solution
                    self?.statusMessage = "Решение получено!"
                    // Автоматически отправляем обратно на ESP32
                    self?.sendSolutionToESP32(solution)

                case .failure(let error):
                    self?.errorMessage = error.localizedDescription
                    self?.statusMessage = "Ошибка"
                    // Перезапускаем ожидание
                    self?.startListeningForPhoto()
                }
            }
        }
    }

    // MARK: - Send Solution to ESP32

    func sendSolutionToESP32(_ solution: String? = nil) {
        let text = solution ?? self.solution ?? ""
        guard !text.isEmpty else { return }

        networkManager.sendSolutionToESP32(text) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.statusMessage = "Решение отправлено на калькулятор!"
                    // Перезапускаем ожидание следующего фото
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        self?.startListeningForPhoto()
                    }

                case .failure(let error):
                    self?.errorMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Manual Capture (для тестирования)

    /// Ручной захват фото с ESP32 (для тестирования)
    func manualCapture() {
        guard selectedDevice != nil else {
            errorMessage = "Сначала выберите устройство"
            return
        }

        isLoading = true
        errorMessage = nil

        // Используем старый endpoint для ручного захвата
        let ip = selectedDevice?.ip ?? "192.168.4.1"
        guard let url = URL(string: "http://\(ip)/capture") else { return }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                self?.isLoading = false

                if let error = error {
                    self?.errorMessage = error.localizedDescription
                    return
                }

                guard let data = data,
                      let image = UIImage(data: data) else {
                    self?.errorMessage = "Ошибка получения фото"
                    return
                }

                self?.capturedImage = image
                // Конвертируем в base64 и отправляем в AI
                if let jpegData = image.jpegData(compressionQuality: 0.8) {
                    let base64 = jpegData.base64EncodedString()
                    self?.handlePhotoReceived(base64Image: base64)
                }
            }
        }.resume()
    }
}
