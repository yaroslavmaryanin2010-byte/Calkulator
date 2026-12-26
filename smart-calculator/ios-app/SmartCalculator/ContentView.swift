// ContentView.swift
// Главный экран приложения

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

                // Изображение с камеры
                if let image = viewModel.capturedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 300)
                        .cornerRadius(12)
                        .padding()
                } else {
                    PlaceholderImageView()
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
                    onCapture: { viewModel.capturePhoto() },
                    onSend: { viewModel.sendSolutionToESP32() },
                    isLoading: viewModel.isLoading,
                    hasImage: viewModel.capturedImage != nil,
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
        }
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
                // Найденные устройства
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

                // Ручной ввод
                Section(header: Text("Ввести IP вручную")) {
                    HStack {
                        TextField("192.168.1.100", text: $manualIP)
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

                // Ранее использованные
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

// MARK: - Subviews

struct PlaceholderImageView: View {
    var body: some View {
        VStack {
            Image(systemName: "camera.fill")
                .font(.system(size: 60))
                .foregroundColor(.gray)

            Text("Нажмите для фото")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(height: 200)
        .frame(maxWidth: .infinity)
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
        .padding()
    }
}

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
            .frame(maxHeight: 200)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(12)
        }
        .padding(.horizontal)
    }
}

struct ControlButtonsView: View {
    let onCapture: () -> Void
    let onSend: () -> Void
    let isLoading: Bool
    let hasImage: Bool
    let hasSolution: Bool

    var body: some View {
        HStack(spacing: 20) {
            Button(action: onCapture) {
                HStack {
                    if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "camera")
                    }
                    Text("Фото")
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.blue)
                .foregroundColor(.white)
                .cornerRadius(12)
            }
            .disabled(isLoading)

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
            }
            .navigationTitle("Настройки")
            .toolbar {
                Button("Готово") {
                    dismiss()
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
