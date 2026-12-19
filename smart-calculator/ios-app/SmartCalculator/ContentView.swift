// ContentView.swift
// Главный экран приложения

import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = CalculatorViewModel()

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                // Статус подключения
                ConnectionStatusView(isConnected: viewModel.isConnected)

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
            .padding()
        }
    }
}

// MARK: - Subviews

struct ConnectionStatusView: View {
    let isConnected: Bool

    var body: some View {
        HStack {
            Circle()
                .fill(isConnected ? Color.green : Color.red)
                .frame(width: 12, height: 12)

            Text(isConnected ? "ESP32 подключен" : "ESP32 не найден")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }
}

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

#Preview {
    ContentView()
}
