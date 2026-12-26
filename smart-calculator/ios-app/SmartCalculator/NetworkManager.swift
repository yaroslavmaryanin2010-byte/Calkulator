// NetworkManager.swift
// Сетевые запросы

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

    // MARK: - Network Scanning

    func scanNetwork(completion: @escaping ([ESP32Device]) -> Void) {
        DispatchQueue.main.async {
            self.isScanning = true
            self.discoveredDevices = []
        }

        // Получаем свой IP для определения подсети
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

        // Используем DispatchQueue для параллельного сканирования
        let scannerQueue = DispatchQueue(label: "com.smartcalc.scanner", qos: .userInitiated, attributes: .concurrent)
        let group = DispatchGroup()

        // Таймер для ограничения общего времени сканирования
        let deadline = DispatchTime.now() + totalScanTimeout
        var cancelled = false

        DispatchQueue.global().asyncAfter(deadline: deadline) {
            cancelled = true
        }

        // Сканируем все IP параллельно с ограничением одновременных запросов
        let semaphore = DispatchSemaphore(value: 20) // Максимум 20 одновременных запросов

        for i in 1...254 {
            if cancelled { break }

            let ip = "\(baseIP).\(i)"

            // Пропускаем свой IP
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

        // Ждём завершения всех проверок или таймаута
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
                if name == "en0" { // WiFi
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

    func capturePhotoFromESP32(completion: @escaping (Result<UIImage, Error>) -> Void) {
        guard let url = URL(string: "\(esp32BaseURL)/capture") else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout * 2 // Больше времени на захват фото

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                completion(.failure(NetworkError.invalidResponse))
                return
            }

            guard httpResponse.statusCode == 200 else {
                completion(.failure(NetworkError.httpError(httpResponse.statusCode)))
                return
            }

            guard let data = data, !data.isEmpty else {
                completion(.failure(NetworkError.noData))
                return
            }

            guard let image = UIImage(data: data) else {
                completion(.failure(NetworkError.invalidImageData))
                return
            }

            completion(.success(image))
        }.resume()
    }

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

    func sendImageToGemini(_ image: UIImage, completion: @escaping (Result<String, Error>) -> Void) {
        guard !geminiProxyURL.isEmpty else {
            completion(.failure(NetworkError.missingProxyURL))
            return
        }

        guard let url = URL(string: geminiProxyURL) else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        // Конвертируем изображение в base64 с проверкой размера
        guard let imageData = image.jpegData(compressionQuality: 0.8) else {
            completion(.failure(NetworkError.invalidImageData))
            return
        }

        // Проверяем размер (максимум 10MB)
        let maxImageSize = 10 * 1024 * 1024
        if imageData.count > maxImageSize {
            completion(.failure(NetworkError.imageTooLarge))
            return
        }

        let base64Image = imageData.base64EncodedString()

        // Формируем запрос для Gemini через прокси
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
        request.timeoutInterval = requestTimeout * 3 // AI может отвечать долго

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

            // Парсим ответ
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
        }
    }
}
