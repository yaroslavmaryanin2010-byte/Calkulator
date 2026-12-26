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
    @Published var discoveredDevices: [ESP32Device] = []
    @Published var isScanning = false
    @Published var selectedDevice: ESP32Device? {
        didSet {
            if let device = selectedDevice {
                checkConnection()
            }
        }
    }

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
                case .failure:
                    self?.isConnected = false
                }
            }
        }
    }

    // MARK: - Photo & AI

    func capturePhoto() {
        guard selectedDevice != nil else {
            errorMessage = "Сначала выберите устройство"
            return
        }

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

        networkManager.sendImageToGemini(image) { [weak self] result in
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
