// CalculatorViewModel.swift
// Бизнес-логика приложения

import SwiftUI
import UIKit

class CalculatorViewModel: ObservableObject {
    // MARK: - Published Properties
    @Published var isConnected = false
    @Published var capturedImage: UIImage?
    @Published var solution: String?
    @Published var isLoading = false
    @Published var errorMessage: String?

    // MARK: - Configuration
    private let esp32BaseURL = "http://192.168.4.1"
    private let claudeAPIKey: String? = nil // TODO: добавить ключ

    // MARK: - Network Manager
    private let networkManager = NetworkManager()

    init() {
        checkConnection()
    }

    // MARK: - Public Methods

    func checkConnection() {
        networkManager.checkESP32Connection { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.isConnected = true
                case .failure:
                    self?.isConnected = false
                }
            }
        }
    }

    func capturePhoto() {
        isLoading = true
        errorMessage = nil

        networkManager.capturePhotoFromESP32 { [weak self] result in
            DispatchQueue.main.async {
                self?.isLoading = false

                switch result {
                case .success(let image):
                    self?.capturedImage = image
                    // Автоматически отправляем в AI
                    self?.solveWithAI()

                case .failure(let error):
                    self?.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func solveWithAI() {
        guard let image = capturedImage else { return }

        isLoading = true

        networkManager.sendImageToClaude(image) { [weak self] result in
            DispatchQueue.main.async {
                self?.isLoading = false

                switch result {
                case .success(let response):
                    self?.solution = response

                case .failure(let error):
                    self?.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func sendSolutionToESP32() {
        guard let solution = solution else { return }

        networkManager.sendSolutionToESP32(solution) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    print("Solution sent to ESP32")

                case .failure(let error):
                    self?.errorMessage = error.localizedDescription
                }
            }
        }
    }
}
