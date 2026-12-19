// NetworkManager.swift
// Сетевые запросы

import Foundation
import UIKit

class NetworkManager {

    // MARK: - ESP32 Configuration
    private let esp32BaseURL = "http://192.168.4.1"

    // MARK: - Claude API Configuration
    // ВНИМАНИЕ: В продакшене хранить в Keychain или использовать свой бэкенд
    // TODO: Добавить свой API ключ или использовать прокси-сервер
    private var claudeAPIKey: String {
        // Получаем из Info.plist или Environment
        return ProcessInfo.processInfo.environment["CLAUDE_API_KEY"] ?? ""
    }

    // MARK: - ESP32 Communication

    func checkESP32Connection(completion: @escaping (Result<Void, Error>) -> Void) {
        guard let url = URL(string: "\(esp32BaseURL)/status") else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 5

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            if let httpResponse = response as? HTTPURLResponse,
               httpResponse.statusCode == 200 {
                completion(.success(()))
            } else {
                completion(.failure(NetworkError.connectionFailed))
            }
        }.resume()
    }

    func capturePhotoFromESP32(completion: @escaping (Result<UIImage, Error>) -> Void) {
        guard let url = URL(string: "\(esp32BaseURL)/capture") else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        URLSession.shared.dataTask(with: url) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            guard let data = data,
                  let image = UIImage(data: data) else {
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

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            if let httpResponse = response as? HTTPURLResponse,
               httpResponse.statusCode == 200 {
                completion(.success(()))
            } else {
                completion(.failure(NetworkError.sendFailed))
            }
        }.resume()
    }

    // MARK: - Claude API

    func sendImageToClaude(_ image: UIImage, completion: @escaping (Result<String, Error>) -> Void) {
        guard !claudeAPIKey.isEmpty else {
            completion(.failure(NetworkError.missingAPIKey))
            return
        }

        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else {
            completion(.failure(NetworkError.invalidURL))
            return
        }

        // Конвертируем изображение в base64
        guard let imageData = image.jpegData(compressionQuality: 0.8) else {
            completion(.failure(NetworkError.invalidImageData))
            return
        }

        let base64Image = imageData.base64EncodedString()

        // Формируем запрос
        let requestBody: [String: Any] = [
            "model": "claude-sonnet-5-5",
            "max_tokens": 2048,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "image",
                            "source": [
                                "type": "base64",
                                "media_type": "image/jpeg",
                                "data": base64Image
                            ]
                        ],
                        [
                            "type": "text",
                            "text": """
                            Ты - помощник для решения учебных задач. Реши задачу на изображении.

                            Формат ответа:
                            1. Если математика: покажи пошаговое решение
                            2. Если физика: напиши формулы и решение
                            3. Если химия: уравнения и объяснение
                            4. Если русский: грамотный анализ

                            Отвечай кратко и по делу. Используй простые символы для формул.
                            """
                        ]
                    ]
                ]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue(claudeAPIKey, forHTTPHeaderField: "x-api-key")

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

            guard let data = data else {
                completion(.failure(NetworkError.noData))
                return
            }

            do {
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

                // Парсим ответ Claude
                if let content = json?["content"] as? [[String: Any]],
                   let firstContent = content.first,
                   let text = firstContent["text"] as? String {
                    completion(.success(text))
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
    case missingAPIKey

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
        case .missingAPIKey:
            return "API ключ не настроен"
        }
    }
}
