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

    @Published var isPresented = false
    @Published private(set) var image: UIImage?
    /// True from the moment the picker opens until an image is loaded or the picker is cancelled.
    @Published private(set) var isChoosingPhoto = false
    /// Changes whenever a new swipe should be allowed (new photo picked or picker cancelled).
    @Published private(set) var swipeGeneration = 0

    weak var recorder: RecorderController?
    /// Called after the full screen photo has been dismissed for good.
    var onExitToGoogle: (() -> Void)?

    private var pendingWork: DispatchWorkItem?
    private weak var activePicker: PHPickerViewController?
    private var pickerHandled = false
    private var isExitingToGoogle = false

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Leaving the app ends the photo session: the clip is saved by the recorder's own
    /// background handling, any pending 5-second action is cancelled, and the cover is dismissed
    /// so returning lands on Google rather than an unrecorded full-screen photo.
    @objc private func appDidEnterBackground() {
        pendingWork?.cancel()
        pendingWork = nil
        guard isPresented || isChoosingPhoto else { return }
        if isChoosingPhoto {
            pickerHandled = true
            activePicker?.dismiss(animated: false)
        }
        isChoosingPhoto = false
        activePicker = nil
        if isPresented {
            recorder?.finishPhotoModeRecordingForSave()
            isExitingToGoogle = true
            isPresented = false
            image = nil
            swipeGeneration += 1
        }
    }

    /// Opens the system photo picker. No photo library permission prompt is needed.
    func pickPhoto() {
        guard !isChoosingPhoto else { return }
        // A previous picker that is somehow still on screen should not be stacked.
        if let activePicker, activePicker.presentingViewController != nil { return }
        isChoosingPhoto = true
        pickerHandled = false
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        activePicker = picker
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard UIApplication.shared.applicationState == .active,
                  let top = Self.topViewController(),
                  top.presentedViewController == nil,
                  top.viewIfLoaded?.window != nil else {
                self.pickerHandled = true
                self.pickerFinishedWithoutImage()
                return
            }
            top.present(picker, animated: true) {
                picker.presentationController?.delegate = self
                // UIKit does not report a swipe-down dismissal through the delegate. A tiny
                // invisible observer reports when the picker's view leaves the window instead.
                let watcher = PickerDismissWatcher(frame: .zero)
                watcher.isUserInteractionEnabled = false
                watcher.onDismissed = { [weak self, weak picker] in
                    guard let self, let picker else { return }
                    self.pickerDisappeared(picker)
                }
                picker.view.addSubview(watcher)
            }
            // If the system never actually presents the picker, do not stay latched.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self, weak picker] in
                guard let self, let picker, self.activePicker === picker, !self.pickerHandled else { return }
                if picker.presentingViewController == nil && picker.view.window == nil {
                    self.pickerHandled = true
                    self.pickerFinishedWithoutImage()
                }
            }
        }
    }

    /// Called when the picker's view goes away without the delegate being told (for example a
    /// downward swipe dismissal). Treated as a cancel so the Photo mode row never gets stuck.
    private func pickerDisappeared(_ picker: PHPickerViewController) {
        DispatchQueue.main.async { [weak self, weak picker] in
            guard let self, let picker, self.activePicker === picker, !self.pickerHandled else { return }
            self.pickerHandled = true
            self.pickerFinishedWithoutImage()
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
            // The swipe stays locked until the picker finishes, so no stray swipe can queue work.
            recorder?.cancelPhotoModeRecording()
            pickPhoto()
        }
    }

    private func photoPicked(_ image: UIImage) {
        pendingWork?.cancel()
        pendingWork = nil
        activePicker = nil
        pickerHandled = true
        isChoosingPhoto = false
        self.image = image
        swipeGeneration += 1
        if !isPresented {
            isPresented = true
        }
        recorder?.startPhotoModeRecording()
    }

    private func pickerFinishedWithoutImage() {
        pendingWork?.cancel()
        pendingWork = nil
        activePicker = nil
        pickerHandled = true
        isChoosingPhoto = false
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

/// PHPickerViewController normally reports selection and Cancel through its delegate, but a
/// swipe-down dismissal can skip the delegate. This invisible subview calls back when the
/// picker's view leaves the window, which closes that gap without subclassing PHPicker.
private final class PickerDismissWatcher: UIView {
    var onDismissed: (() -> Void)?
    private var wasInWindow = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            wasInWindow = true
        } else if wasInWindow {
            wasInWindow = false
            onDismissed?()
        }
    }
}

extension PhotoModeController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        guard !pickerHandled else { return }
        pickerHandled = true
        picker.dismiss(animated: true) { [weak self] in
            DispatchQueue.main.async { self?.loadPickedPhoto(from: results) }
        }
    }

    private func loadPickedPhoto(from results: [PHPickerResult]) {
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
            pickerFinishedWithoutImage()
            return
        }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            DispatchQueue.main.async {
                guard let self, self.isChoosingPhoto else { return }
                if let image = object as? UIImage {
                    self.photoPicked(image)
                } else {
                    self.pickerFinishedWithoutImage()
                }
            }
        }
    }
}

extension PhotoModeController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard !pickerHandled else { return }
        pickerHandled = true
        DispatchQueue.main.async { [weak self] in self?.pickerFinishedWithoutImage() }
    }
}

/// Full screen photo on black. Swiping down (finger moving down) saves and leaves; swiping up
/// (finger moving up) drops the take and asks for another photo. Both need a long swipe, play
/// one haptic, and wait five seconds before doing anything.
struct PhotoModeView: View {
    @ObservedObject var photoMode: PhotoModeController
    @ObservedObject var recorder: RecorderController
    @AppStorage(PhotoSensitivity.storageKey) private var sensitivity = PhotoSensitivity.defaultSensitivity

    @State private var swipeLocked = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if let image = photoMode.image {
                    if sensitivity == .high {
                        // High: zoom the photo until it covers the whole screen, cropping the excess.
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    } else {
                        // Low: whole photo at its own proportions, with black filling the rest.
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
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
        guard !swipeLocked, !photoMode.isChoosingPhoto else { return }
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
