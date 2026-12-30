// NetworkManager.swift
// Новая логика: iPhone = прокси для ESP32 → AI

import Foundation
import UIKit
import SwiftUI

// MARK: - Device Model

struct ESP32Device: Identifiable, Hashable {
    let id: String
    let ip: String
    let name: String

    init(ip: String, name: String = "ESP32 Calculator") {
        self.id = ip
        self.ip = ip
        self.name = name
    }
}

class NetworkManager: ObservableObject {

    // MARK: - Published Properties
    @Published var discoveredDevices: [ESP32Device] = []
    @Published var isScanning = false
    @Published var selectedDevice: ESP32Device?

    // MARK: - Configuration
    @AppStorage("esp32IP") private var savedIP: String = ""

    private var geminiProxyURL: String {
        UserDefaults.standard.string(forKey: "geminiProxyURL") ?? ""
    }

    // MARK: - Timeouts
    private let scanTimeout: TimeInterval = 2.0
    private let requestTimeout: TimeInterval = 10.0
    private let totalScanTimeout: TimeInterval = 15.0
    private let pollInterval: TimeInterval = 1.0  // Опрос ESP32 каждую секунду

    // MARK: - Polling
    private var pollTimer: Timer?
    private var isPolling = false

    // MARK: - Device Selection

    func setSelectedDevice(_ device: ESP32Device?) {
        selectedDevice = device
        if let ip = device?.ip {
            savedIP = ip
        }
    }

    func loadSavedDevice() {
        if !savedIP.isEmpty {
            selectedDevice = ESP32Device(ip: savedIP)
        }
    }

    // MARK: - Polling for Photo Ready

    /// Запуск опроса ESP32 на предмет готовности фото
    func startPollingForCapture(
        onPhotoReady: @escaping (String) -> Void,
        onError: @escaping (String) -> Void
    ) {
        guard !isPolling else { return }
        isPolling = true

        pollTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.checkCaptureReady(onPhotoReady: onPhotoReady, onError: onError)
        }

        // Сразу проверяем
        checkCaptureReady(onPhotoReady: onPhotoReady, onError: onError)
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        isPolling = false
    }

    private func checkCaptureReady(
        onPhotoReady: @escaping (String) -> Void,
        onError: @escaping (String) -> Void
    ) {
        let ip = selectedDevice?.ip ?? savedIP
        guard !ip.isEmpty,
              let url = URL(string: "http://\(ip)/capture_ready") else {
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 2.0
        request.httpMethod = "GET"

        URLSession.shared.dataTask(with: request) { data, response, error in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ready = json["ready"] as? Bool,
                  ready else {
                return
            }

            // Фото готово! Забираем
            DispatchQueue.main.async {
                self.stopPolling()
                self.fetchCapturedPhoto(onPhotoReady: onPhotoReady, onError: onError)
            }
        }.resume()
    }

    private func fetchCapturedPhoto(
        onPhotoReady: @escaping (String) -> Void,
        onError: @escaping (String) -> Void
    ) {
        let ip = selectedDevice?.ip ?? savedIP
        guard let url = URL(string: "http://\(ip)/get_capture") else {
            onError("Invalid URL")
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                DispatchQueue.main.async {
                    onError(error.localizedDescription)
                }
                return
            }

            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let base64Image = json["image"] as? String else {
                DispatchQueue.main.async {
                    onError("Invalid response")
                }
                return
            }

            // Отправляем в AI
            DispatchQueue.main.async {
                onPhotoReady(base64Image)
            }
        }.resume()
    }

    // MARK: - Network Scanning

    func scanNetwork(completion: @escaping ([ESP32Device]) -> Void) {
        DispatchQueue.main.async {
            self.isScanning = true
            self.discoveredDevices = []
        }

        guard let localIP = getLocalIPAddress() else {
            DispatchQueue.main.async {
                self.isScanning = false
            }
            completion([])
            return
        }

        let subnet = localIP.components(separatedBy: ".")
        guard subnet.count == 4 else {
            DispatchQueue.main.async {
                self.isScanning = false
            }
            completion([])
            return
        }

        let baseIP = "\(subnet[0]).\(subnet[1]).\(subnet[2])"
        var foundDevices: [ESP32Device] = []

        let scannerQueue = DispatchQueue(label: "com.smartcalc.scanner", qos: .userInitiated, attributes: .concurrent)
        let group = DispatchGroup()

        let deadline = DispatchTime.now() + totalScanTimeout
        var cancelled = false

        DispatchQueue.global().asyncAfter(deadline: deadline) {
            cancelled = true
        }

        let semaphore = DispatchSemaphore(value: 20)

        for i in 1...254 {
            if cancelled { break }

            let ip = "\(baseIP).\(i)"

            if ip == localIP { continue }

            group.enter()
            scannerQueue.async {
                semaphore.wait()

                guard !cancelled else {
                    semaphore.signal()
                    group.leave()
                    return
                }

                self.checkDevice(at: ip) { isDevice in
                    if isDevice {
                        DispatchQueue.main.async {
                            let device = ESP32Device(ip: ip)
                            foundDevices.append(device)
                            self.discoveredDevices = foundDevices.sorted { $0.ip < $1.ip }
                        }
                    }
                    semaphore.signal()
                    group.leave()
                }
            }
        }

        group.notify(queue: .main) {
            self.isScanning = false
            completion(self.discoveredDevices)
        }
    }

    private func checkDevice(at ip: String, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "http://\(ip)/status") else {
            completion(false)
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = scanTimeout
        request.httpMethod = "GET"

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  json["mode"] != nil else {
                completion(false)
                return
            }
            completion(true)
        }
        task.resume()
    }

    private func getLocalIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?

        guard getifaddrs(&ifaddr) == 0 else { return nil }
        guard let firstAddr = ifaddr else { return nil }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family

            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                                &hostname, socklen_t(hostname.count),
                                nil, socklen_t(0), NI_NUMERICHOST)
                    address = String(cString: hostname)
                }
            }
        }

        freeifaddrs(ifaddr)
        return address
    }

    // MARK: - ESP32 Communication

    private var esp32BaseURL: String {
        let ip = selectedDevice?.ip ?? savedIP
        return "http://\(ip)"
    }

    func checkESP32Connection(completion: @escaping (Result<Void, Error>) -> Void) {
        guard !esp32BaseURL.isEmpty, selectedDevice != nil || !savedIP.isEmpty else {
            completion(.failure(NetworkError.noDeviceSelected))
            return
        }

        guard let url = URL(string: "\(esp32BaseURL)/status") else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                completion(.failure(NetworkError.invalidResponse))
                return
            }

            switch httpResponse.statusCode {
            case 200:
                completion(.success(()))
            case 401, 403:
                completion(.failure(NetworkError.unauthorized))
            case 404:
                completion(.failure(NetworkError.notFound))
            case 500...599:
                completion(.failure(NetworkError.serverError(httpResponse.statusCode)))
            default:
                completion(.failure(NetworkError.connectionFailed))
            }
        }.resume()
    }

    /// Отправка URL прокси на ESP32 (чтобы ESP32 знал куда отправлять)
    func configureESP32(proxyURL: String, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let url = URL(string: "\(esp32BaseURL)/config") else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = requestTimeout

        let body = ["proxy_url": proxyURL]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                completion(.failure(NetworkError.sendFailed))
                return
            }

            completion(.success(()))
        }.resume()
    }

    /// Отправка решения обратно на ESP32
    func sendSolutionToESP32(_ solution: String, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let url = URL(string: "\(esp32BaseURL)/solution") else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = solution.data(using: .utf8)
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = requestTimeout

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                completion(.failure(NetworkError.invalidResponse))
                return
            }

            if httpResponse.statusCode == 200 {
                completion(.success(()))
            } else {
                completion(.failure(NetworkError.sendFailed))
            }
        }.resume()
    }

    // MARK: - Gemini API (через прокси)

    /// Отправка base64 изображения в Gemini
    func sendBase64ToGemini(_ base64Image: String, completion: @escaping (Result<String, Error>) -> Void) {
        guard !geminiProxyURL.isEmpty else {
            completion(.failure(NetworkError.missingProxyURL))
            return
        }

        guard let url = URL(string: geminiProxyURL) else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        let requestBody: [String: Any] = [
            "image": base64Image,
            "prompt": """
            Реши задачу на этом изображении.

            Формат ответа:
            1. Если математика: покажи пошаговое решение
            2. Если физика: напиши формулы и решение
            3. Если химия: уравнения и объяснение
            4. Если русский: грамотный анализ

            Отвечай кратко и по делу на русском языке.
            """
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = requestTimeout * 3

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        } catch {
            completion(.failure(error))
            return
        }

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                completion(.failure(NetworkError.invalidResponse))
                return
            }

            guard let data = data else {
                completion(.failure(NetworkError.noData))
                return
            }

            do {
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(NetworkError.invalidResponse))
                    return
                }

                if let solution = json["solution"] as? String {
                    completion(.success(solution))
                } else if let errorMessage = json["error"] as? String {
                    completion(.failure(NetworkError.apiError(errorMessage)))
                } else {
                    completion(.failure(NetworkError.invalidResponse))
                }
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}

// MARK: - Errors

enum NetworkError: LocalizedError {
    case invalidURL
    case connectionFailed
    case invalidImageData
    case invalidResponse
    case noData
    case sendFailed
    case missingProxyURL
    case apiError(String)
    case noDeviceSelected
    case unauthorized
    case notFound
    case serverError(Int)
    case httpError(Int)
    case imageTooLarge
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Неверный URL"
        case .connectionFailed:
            return "Не удалось подключиться к ESP32"
        case .invalidImageData:
            return "Ошибка обработки изображения"
        case .invalidResponse:
            return "Неверный ответ сервера"
        case .noData:
            return "Нет данных"
        case .sendFailed:
            return "Ошибка отправки данных"
        case .missingProxyURL:
            return "URL прокси не настроен. Укажите его в настройках."
        case .apiError(let message):
            return "Ошибка API: \(message)"
        case .noDeviceSelected:
            return "Устройство не выбрано. Нажмите «Поиск» для сканирования сети."
        case .unauthorized:
            return "Нет доступа к устройству"
        case .notFound:
            return "Устройство не найдено"
        case .serverError(let code):
            return "Ошибка сервера (код \(code))"
        case .httpError(let code):
            return "Ошибка HTTP: \(code)"
        case .imageTooLarge:
            return "Изображение слишком большое (максимум 10MB)"
        case .notConfigured:
            return "ESP32 не настроен"
        }
    }
}
