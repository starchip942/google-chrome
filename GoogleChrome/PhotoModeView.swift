import Combine
import PhotosUI
import SwiftUI
import UIKit

/// Drives Photo mode: pick one picture, show it full screen on black, record with the front
/// camera while it is up, and react to long vertical swipes after a five second delay.
final class PhotoModeController: NSObject, ObservableObject {
    enum PendingAction {
        case save
        case pickAnother
    }

    @Published private(set) var isPresented = false
    @Published private(set) var image: UIImage?
    /// Changes whenever a new swipe should be allowed (new photo picked or picker cancelled).
    @Published private(set) var swipeGeneration = 0

    weak var recorder: RecorderController?
    /// Called after the full screen photo has been dismissed for good.
    var onExitToGoogle: (() -> Void)?

    private var pendingWork: DispatchWorkItem?
    private var isPickerOpen = false
    private var isExitingToGoogle = false

    /// Opens the system photo picker. No photo library permission prompt is needed.
    func pickPhoto() {
        guard !isPickerOpen else { return }
        isPickerOpen = true
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let top = Self.topViewController() else {
                self.isPickerOpen = false
                return
            }
            top.present(picker, animated: true)
        }
    }

    /// Haptic has already played; wait five seconds, then do the task.
    func schedule(_ action: PendingAction) {
        pendingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async { self?.performPending(action) }
        }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    /// Called by the full screen cover after it has finished dismissing.
    func coverDismissed() {
        guard isExitingToGoogle else { return }
        isExitingToGoogle = false
        onExitToGoogle?()
    }

    private func performPending(_ action: PendingAction) {
        guard isPresented else { return }
        pendingWork = nil
        switch action {
        case .save:
            // Finger moved down: stop and save, close the photo, then report back to BrowserView.
            recorder?.finishPhotoModeRecordingForSave()
            isExitingToGoogle = true
            isPresented = false
            image = nil
            swipeGeneration += 1
        case .pickAnother:
            // Finger moved up: drop this take without saving and ask for another photo.
            recorder?.cancelPhotoModeRecording()
            swipeGeneration += 1
            pickPhoto()
        }
    }

    private func photoPicked(_ image: UIImage) {
        self.image = image
        swipeGeneration += 1
        if !isPresented {
            isPresented = true
        }
        recorder?.startPhotoModeRecording()
    }

    private func pickerFinishedWithoutImage() {
        guard isPresented else { return }
        // Cancelled while picking another photo: the previous take was dropped, so record again
        // with the photo that is still on screen.
        swipeGeneration += 1
        recorder?.startPhotoModeRecording()
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return nil }
        var top = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

extension PhotoModeController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            DispatchQueue.main.async { self?.loadPickedPhoto(from: results) }
        }
    }

    private func loadPickedPhoto(from results: [PHPickerResult]) {
        isPickerOpen = false
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
            pickerFinishedWithoutImage()
            return
        }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if let image = object as? UIImage {
                    self.photoPicked(image)
                } else {
                    self.pickerFinishedWithoutImage()
                }
            }
        }
    }
}

/// Full screen photo on black. Swiping down (finger moving down) saves and leaves; swiping up
/// (finger moving up) drops the take and asks for another photo. Both need a long swipe, play
/// one haptic, and wait five seconds before doing anything.
struct PhotoModeView: View {
    @ObservedObject var photoMode: PhotoModeController
    @ObservedObject var recorder: RecorderController

    @State private var swipeLocked = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if let image = photoMode.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 20, coordinateSpace: .local)
                    .onEnded { value in handleSwipe(value, in: proxy.size) }
            )
            .onChange(of: photoMode.swipeGeneration) { _, _ in
                swipeLocked = false
            }
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }

    private func handleSwipe(_ value: DragGesture.Value, in size: CGSize) {
        guard !swipeLocked else { return }
        let horizontal = abs(value.translation.width)
        let vertical = value.translation.height
        // A deliberately long swipe: at least 200 pt and roughly 40% of the screen height.
        let needed = max(200, min(size.height * 0.4, 360))
        guard abs(vertical) >= needed, abs(vertical) > horizontal * 1.5 else { return }

        swipeLocked = true
        let haptic = UIImpactFeedbackGenerator(style: .medium)
        haptic.prepare()
        haptic.impactOccurred()

        if vertical > 0 {
            photoMode.schedule(.save)
        } else {
            photoMode.schedule(.pickAnother)
        }
    }
}
