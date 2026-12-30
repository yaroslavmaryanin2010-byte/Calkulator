// ContentView.swift
// Главный экран приложения - iPhone как прокси для ESP32

import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = CalculatorViewModel()
    @State private var showingSettings = false
    @State private var showingDevicePicker = false

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                // Выбор устройства
                DeviceSelectionView(
                    selectedDevice: viewModel.selectedDevice,
                    isConnected: viewModel.isConnected,
                    isScanning: viewModel.isScanning,
                    onTap: { showingDevicePicker = true }
                )

                // Статус
                StatusView(
                    message: viewModel.statusMessage,
                    isWaiting: viewModel.isWaitingForPhoto,
                    isLoading: viewModel.isLoading
                )

                // Изображение с камеры
                if let image = viewModel.capturedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 250)
                        .cornerRadius(12)
                        .padding()
                } else {
                    WaitingForPhotoView()
                }

                // Ошибка
                if let error = viewModel.errorMessage {
                    ErrorView(message: error)
                }

                // Решение AI
                if let solution = viewModel.solution {
                    SolutionView(solution: solution)
                }

                Spacer()

                // Кнопки управления
                ControlButtonsView(
                    onManualCapture: { viewModel.manualCapture() },
                    onSend: { viewModel.sendSolutionToESP32() },
                    isLoading: viewModel.isLoading,
                    hasSolution: viewModel.solution != nil
                )
            }
            .navigationTitle("Smart Calculator")
            .toolbar {
                Button(action: { showingSettings = true }) {
                    Image(systemName: "gearshape.fill")
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView(viewModel: viewModel)
            }
            .sheet(isPresented: $showingDevicePicker) {
                DevicePickerSheet(viewModel: viewModel)
            }
            .padding()
            .onAppear {
                if viewModel.isConnected {
                    viewModel.startListeningForPhoto()
                }
            }
        }
    }
}

// MARK: - Status View

struct StatusView: View {
    let message: String
    let isWaiting: Bool
    let isLoading: Bool

    var body: some View {
        HStack {
            if isLoading {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle())
            } else if isWaiting {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .foregroundColor(.green)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.blue)
            }

            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
        .padding(.horizontal)
    }
}

// MARK: - Waiting for Photo View

struct WaitingForPhotoView: View {
    var body: some View {
        VStack {
            Image(systemName: "camera.fill")
                .font(.system(size: 60))
                .foregroundColor(.gray)

            Text("Нажмите кнопку на калькуляторе")
                .font(.headline)
                .foregroundColor(.secondary)

            Text("для захвата фото")
                .font(.subheadline)
                .foregroundColor(.gray)

            ProgressView()
                .padding(.top, 10)
        }
        .frame(height: 200)
        .frame(maxWidth: .infinity)
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
        .padding()
    }
}

// MARK: - Device Selection View

struct DeviceSelectionView: View {
    let selectedDevice: ESP32Device?
    let isConnected: Bool
    let isScanning: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack {
                Circle()
                    .fill(isConnected ? Color.green : Color.orange)
                    .frame(width: 12, height: 12)

                if isScanning {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle())
                    Text("Поиск устройств...")
                        .foregroundColor(.secondary)
                } else if let device = selectedDevice {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.name)
                            .font(.headline)
                        Text(device.ip)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } else {
                    Text("Нажмите для поиска устройств")
                        .foregroundColor(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color.gray.opacity(0.1))
            .cornerRadius(12)
        }
        .buttonStyle(PlainButtonStyle())
        .padding(.horizontal)
    }
}

// MARK: - Device Picker Sheet

struct DevicePickerSheet: View {
    @ObservedObject var viewModel: CalculatorViewModel
    @Environment(\.dismiss) var dismiss
    @State private var manualIP: String = ""
    @AppStorage("esp32IP") private var savedIP: String = ""

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Найденные устройства")) {
                    if viewModel.discoveredDevices.isEmpty && !viewModel.isScanning {
                        Text("Устройства не найдены")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(viewModel.discoveredDevices) { device in
                            DeviceRow(device: device, isSelected: viewModel.selectedDevice?.id == device.id) {
                                viewModel.selectDevice(device)
                                dismiss()
                            }
                        }
                    }
                }

                Section(header: Text("Ввести IP вручную")) {
                    HStack {
                        TextField("192.168.4.1", text: $manualIP)
                            .keyboardType(.decimalPad)
                            .autocapitalization(.none)

                        Button("Выбрать") {
                            if !manualIP.isEmpty {
                                let device = ESP32Device(ip: manualIP)
                                viewModel.selectDevice(device)
                                dismiss()
                            }
                        }
                        .disabled(manualIP.isEmpty)
                    }
                }

                if !savedIP.isEmpty {
                    Section(header: Text("Недавние")) {
                        Button(action: {
                            let device = ESP32Device(ip: savedIP)
                            viewModel.selectDevice(device)
                            dismiss()
                        }) {
                            HStack {
                                Image(systemName: "clock")
                                Text(savedIP)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Выбор устройства")
            .toolbar {
                ToolbarItem(leading: Button("Отмена") { dismiss() })
                ToolbarItem(trailing: Button(action: { viewModel.scanForDevices() }) {
                    if viewModel.isScanning {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                })
            }
            .onAppear {
                viewModel.scanForDevices()
            }
        }
    }
}

struct DeviceRow: View {
    let device: ESP32Device
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack {
                Image(systemName: "cpu")
                    .foregroundColor(.blue)

                VStack(alignment: .leading) {
                    Text(device.name)
                        .font(.headline)
                    Text(device.ip)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                }
            }
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Solution View

struct SolutionView: View {
    let solution: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Решение:")
                .font(.headline)
                .foregroundColor(.green)

            ScrollView {
                Text(solution)
                    .font(.body)
                    .padding()
            }
            .frame(maxHeight: 180)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(12)
        }
        .padding(.horizontal)
    }
}

// MARK: - Control Buttons View

struct ControlButtonsView: View {
    let onManualCapture: () -> Void
    let onSend: () -> Void
    let isLoading: Bool
    let hasSolution: Bool

    var body: some View {
        HStack(spacing: 20) {
            // Ручной захват (для тестирования)
            Button(action: onManualCapture) {
                HStack {
                    if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "camera.aperture")
                    }
                    Text("Тест фото")
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.orange)
                .foregroundColor(.white)
                .cornerRadius(12)
            }
            .disabled(isLoading)

            // Отправить решение
            Button(action: onSend) {
                HStack {
                    Image(systemName: "paperplane.fill")
                    Text("Отправить")
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(hasSolution ? Color.green : Color.gray)
                .foregroundColor(.white)
                .cornerRadius(12)
            }
            .disabled(!hasSolution || isLoading)
        }
        .padding()
    }
}

// MARK: - Error View

struct ErrorView: View {
    let message: String

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.red)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.red)
        }
        .padding()
        .background(Color.red.opacity(0.1))
        .cornerRadius(8)
        .padding(.horizontal)
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @ObservedObject var viewModel: CalculatorViewModel
    @Environment(\.dismiss) var dismiss
    @AppStorage("geminiProxyURL") private var proxyURL = ""
    @AppStorage("esp32IP") private var esp32IP = "192.168.4.1"

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("ESP32")) {
                    TextField("IP адрес", text: $esp32IP)
                        .keyboardType(.decimalPad)
                        .autocapitalization(.none)
                }

                Section(header: Text("Gemini Proxy")) {
                    TextField("URL прокси", text: $proxyURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .textContentType(.URL)

                    Text("Разверните proxy-worker.js на Cloudflare Workers (бесплатно) и укажите URL здесь")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section(header: Text("Инструкция")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1. Подключитесь к WiFi 'SmartCalc'")
                        Text("2. Выберите устройство в приложении")
                        Text("3. Нажмите кнопку на калькуляторе")
                        Text("4. Решение появится на дисплее")
                    }
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Настройки")
            .toolbar {
                Button("Готово") {
                    // Отправляем конфигурацию на ESP32
                    viewModel.configureESP32Proxy()
                    dismiss()
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
