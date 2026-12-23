import PhotosUI
import SwiftUI

struct ScenePhotoControls: View {
    @ObservedObject var model: PracticeViewModel
    let replacing: Bool
    @State private var pickedImage: PhotosPickerItem?
    @State private var showingPhotos = false
    @State private var showingCamera = false
    @State private var cameraPermissionTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 12) {
            if model.loadingImage {
                HStack {
                    ProgressView().tint(Color.forest)
                    Text("正在处理照片…").font(.subheadline)
                    Spacer()
                    Button("取消") { model.cancelImageLoading() }
                        .accessibilityIdentifier("cancel-image")
                }
                .paperCard()
            }

            if CameraService.isAvailable {
                Button {
                    cancelPendingSelection()
                    cameraPermissionTask?.cancel()
                    cameraPermissionTask = Task {
                        do {
                            try await CameraService.authorize()
                            try Task.checkCancellation()
                            showingCamera = true
                        } catch is CancellationError {
                            return
                        } catch {
                            guard !Task.isCancelled else { return }
                            model.error = error.localizedDescription
                        }
                    }
                } label: {
                    Label("拍摄照片", systemImage: "camera")
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("capture-photo")
            }
            if CameraService.isAvailable || replacing {
                photoButton.buttonStyle(SecondaryButtonStyle())
            } else {
                photoButton.buttonStyle(PrimaryButtonStyle())
            }
        }
        .photosPicker(isPresented: $showingPhotos, selection: $pickedImage, matching: .images)
        .onChange(of: pickedImage) { _, item in
            guard let item else { return }
            model.loadPhoto { try await item.loadTransferable(type: Data.self) }
            pickedImage = nil
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker { result in
                showingCamera = false
                switch result {
                case .success(let capture):
                    if let capture { model.loadCameraPhoto(capture) }
                case .failure(let error): model.error = error.localizedDescription
                }
            }
            .ignoresSafeArea()
        }
        .onDisappear { cameraPermissionTask?.cancel() }
    }
    private var photoButton: some View {
        Button {
            cancelPendingSelection()
            showingPhotos = true
        } label: {
            Label(replacing ? "重新选图" : "从相册选择图片", systemImage: "photo.on.rectangle.angled")
        }
        .accessibilityIdentifier(replacing ? "replace-photo" : "choose-photo")
    }

    private func cancelPendingSelection() {
        if model.loadingImage { model.cancelImageLoading() }
        if model.generatingScene { model.cancelGeneration() }
    }
}
