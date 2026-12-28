import AVFoundation
import Combine
import Photos
import UIKit

/// Records the camera while the browser is in TOR mode.
///
/// - Signature Style X (the default) uses the back camera, O uses the front camera.
/// - Tries 4K at 60 fps first, then 4K at 30 fps, then the best format the camera offers.
/// - The flashlight/torch is never touched. Only the video input, its format and its frame
///   duration are configured, so there is no torch code that could crash on an iPhone 11.
/// - Leaving the app stops and saves an active recording. Coming back never starts one by itself.
final class RecorderController: NSObject, ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var isBusy = false
    @Published private(set) var lastError: String?

    private enum Phase {
        case idle, starting, recording, stopping
    }

    private let session = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let sessionQueue = DispatchQueue(label: "RadarBrowser.recorder.session")

    // Everything below is used on the main thread only.
    private var phase: Phase = .idle
    private var wantsRecording = false
    private var selectedStyle: SignatureStyle = .defaultStyle
    private var micGranted = false
    private var startToken = 0
    private var didHandleLaunch = false
    private var isInBackground = false
    private var photoAccessRequested = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    // Written on sessionQueue, read on the main thread after the queue hands over.
    private var configuredStyle: SignatureStyle?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
        }
    }

    // MARK: - Entry points (main thread)

    /// Called once when the browser first appears. A fresh launch in TOR mode starts recording.
    func handleLaunch(browserMode: BrowserMode) {
        guard !didHandleLaunch else { return }
        didHandleLaunch = true
        syncSelectedStyle()
        guard browserMode == .tor else { return }
        startRecording()
    }

    /// Switching the Browser row to TOR starts recording; switching it back to Google stops and saves.
    func browserModeChanged(to mode: BrowserMode) {
        if mode == .tor {
            startRecording()
        } else {
            stopRecording()
        }
    }

    /// Signature Style X is the back camera, O is the front camera. Changing it while recording
    /// saves the current clip and continues with the other camera.
    func signatureStyleChanged(to style: SignatureStyle) {
        selectedStyle = style
        guard wantsRecording, phase == .recording else { return }
        beginStopping()
    }

    /// The Recorder row in Settings: Start when stopped, Stop when recording.
    func toggleManualRecording() {
        if wantsRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        syncSelectedStyle()
        guard !wantsRecording else { return }
        lastError = nil
        if phase == .stopping {
            // The previous clip is still being finished; continue once it is saved.
            wantsRecording = true
            return
        }
        wantsRecording = true

        requestCameraAccess { [weak self] granted in
            guard let self else { return }
            guard granted else {
                self.fail("Camera access is off. Allow the camera for this app in Settings to record.")
                return
            }
            self.requestMicrophoneAccess { micGranted in
                self.micGranted = micGranted
                self.requestPhotoAccessIfNeeded()
                self.beginSessionStart()
            }
        }
    }

    func stopRecording() {
        wantsRecording = false
        switch phase {
        case .recording:
            beginStopping()
        case .starting:
            startToken += 1
            phase = .idle
            isBusy = false
            updatePublished()
            sessionQueue.async { [session] in
                if session.isRunning { session.stopRunning() }
            }
        case .idle, .stopping:
            break
        }
    }

    // MARK: - Permissions

    private func requestCameraAccess(_ completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        default:
            completion(false)
        }
    }

    private func requestMicrophoneAccess(_ completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        default:
            completion(false)
        }
    }

    private func requestPhotoAccessIfNeeded() {
        guard !photoAccessRequested else { return }
        photoAccessRequested = true
        if PHPhotoLibrary.authorizationStatus(for: .addOnly) == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { _ in }
        }
    }

    // MARK: - Session (main thread hands work to sessionQueue)

    private func beginSessionStart() {
        guard wantsRecording, phase != .recording else { return }
        startToken += 1
        let token = startToken
        phase = .starting
        isBusy = true
        updatePublished()

        let style = selectedStyle
        let includeAudio = micGranted
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let ready = self.configureSession(style: style, includeAudio: includeAudio)
            guard ready else {
                DispatchQueue.main.async { self.sessionFailed(token: token) }
                return
            }
            self.session.startRunning()
            DispatchQueue.main.async { self.sessionDidStart(token: token) }
        }
    }

    private func sessionFailed(token: Int) {
        guard token == startToken else { return }
        fail("Could not start the camera on this device.")
    }

    private func fail(_ message: String) {
        wantsRecording = false
        phase = .idle
        isBusy = false
        lastError = message
        updatePublished()
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    /// Moves to `.stopping` and asks the movie output to finish the current file.
    private func beginStopping() {
        guard phase == .recording else { return }
        phase = .stopping
        isBusy = true
        updatePublished()
        sessionQueue.async { [weak self] in
            guard let self, self.movieOutput.isRecording else { return }
            self.movieOutput.stopRecording()
        }
    }

    private func sessionDidStart(token: Int) {
        guard token == startToken else { return }
        guard wantsRecording else {
            phase = .idle
            isBusy = false
            updatePublished()
            sessionQueue.async { [session] in
                if session.isRunning { session.stopRunning() }
            }
            return
        }
        // Signature Style was changed while the session was still starting up.
        if configuredStyle != selectedStyle {
            phase = .idle
            updatePublished()
            sessionQueue.async { [session] in
                if session.isRunning { session.stopRunning() }
            }
            beginSessionStart()
            return
        }

        let url = newRecordingURL()
        phase = .recording
        isBusy = false
        updatePublished()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    // MARK: - Session configuration (sessionQueue)

    private func configureSession(style: SignatureStyle, includeAudio: Bool) -> Bool {
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        // inputPriority lets the device's activeFormat (chosen below) decide the resolution and fps.
        session.sessionPreset = .inputPriority

        for input in session.inputs {
            session.removeInput(input)
        }

        let position: AVCaptureDevice.Position = style == .x ? .back : .front
        let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
            ?? AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: position)
        guard let camera,
              let videoInput = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(videoInput) else {
            return false
        }
        session.addInput(videoInput)

        if includeAudio,
           let microphone = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: microphone),
           session.canAddInput(audioInput) {
            session.addInput(audioInput)
        }

        if !session.outputs.contains(movieOutput) {
            guard session.canAddOutput(movieOutput) else { return false }
            session.addOutput(movieOutput)
        }

        configureFormat(for: camera)

        // Record upright in portrait and use HEVC when offered, since 4K 60 usually needs it.
        if let connection = movieOutput.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
            if movieOutput.availableVideoCodecTypes.contains(.hevc) {
                movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: connection)
            }
        }

        configuredStyle = style
        return true
    }

    /// Picks 4K 60, else 4K 30, else the largest format the camera has. Never touches the torch.
    private func configureFormat(for device: AVCaptureDevice) {
        let fourK = device.formats.filter {
            let size = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            return size.width == 3840 && size.height == 2160
        }

        let chosen: AVCaptureDevice.Format?
        let desiredFPS: Double

        if let format = fourK.first(where: { !$0.isVideoHDRSupported && supports($0, fps: 60) })
            ?? fourK.first(where: { supports($0, fps: 60) }) {
            chosen = format
            desiredFPS = 60
        } else if let format = fourK.first(where: { !$0.isVideoHDRSupported && supports($0, fps: 30) })
            ?? fourK.first(where: { supports($0, fps: 30) }) {
            chosen = format
            desiredFPS = 30
        } else {
            // This camera has no 4K format at all (some front cameras): use the best it offers.
            let bySize = device.formats.sorted { pixelCount($0) > pixelCount($1) }
            if let format = bySize.first(where: { supports($0, fps: 30) }) {
                chosen = format
                desiredFPS = 30
            } else {
                chosen = bySize.first
                desiredFPS = 30
            }
        }

        guard let chosen else { return }
        let ranges = chosen.videoSupportedFrameRateRanges
        let lowest = ranges.map(\.minFrameRate).min() ?? 1
        let highest = ranges.map(\.maxFrameRate).max() ?? desiredFPS
        let fps = min(max(desiredFPS, lowest), highest)
        let duration = CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))

        // Only format and frame duration are locked. Torch/flashlight APIs are not used at all.
        do {
            try device.lockForConfiguration()
            device.activeFormat = chosen
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
        } catch {
            // Keep the camera's default format if it cannot be changed.
        }
    }

    private func supports(_ format: AVCaptureDevice.Format, fps: Double) -> Bool {
        format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= fps && fps <= $0.maxFrameRate }
    }

    private func pixelCount(_ format: AVCaptureDevice.Format) -> Int {
        let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        return Int(size.width) * Int(size.height)
    }

    // MARK: - Finishing and saving (main thread)

    fileprivate func recordingDidFinish(at url: URL, finishedOK: Bool, error: Error?) {
        let shouldRestart = wantsRecording && !isInBackground
        phase = .idle
        isBusy = false
        updatePublished()

        // The session is not needed while the file is saved; the next start configures it fresh.
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }

        if finishedOK, FileManager.default.fileExists(atPath: url.path) {
            deliver(url)
        } else {
            try? FileManager.default.removeItem(at: url)
            if let error {
                lastError = "Recording stopped: \(error.localizedDescription)"
            }
            finishBackgroundTask()
        }

        if shouldRestart {
            beginSessionStart()
        } else {
            wantsRecording = false
        }
    }

    /// Moves the clip into the app's Documents/Recordings, then saves it to Photos.
    /// If Photos is not allowed, the copy in Documents/Recordings is kept.
    private func deliver(_ url: URL) {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: recordingsDirectory, withIntermediateDirectories: true)
            let destination = recordingsDirectory.appendingPathComponent("Recording-\(Self.fileStamp()).mov")
            try fileManager.moveItem(at: url, to: destination)
            saveToPhotos(destination)
        } catch {
            try? fileManager.removeItem(at: url)
            lastError = "Could not save the recording."
            finishBackgroundTask()
        }
    }

    private func saveToPhotos(_ url: URL) {
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited:
            writeToPhotos(url)
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
                if status == .authorized || status == .limited {
                    self?.writeToPhotos(url)
                } else {
                    DispatchQueue.main.async { self?.finishBackgroundTask() }
                }
            }
        default:
            finishBackgroundTask()
        }
    }

    private func writeToPhotos(_ url: URL) {
        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        } completionHandler: { [weak self] saved, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if saved {
                    try? FileManager.default.removeItem(at: url)
                } else if let error {
                    self.lastError = "Saved in Files only: \(error.localizedDescription)"
                }
                self.finishBackgroundTask()
            }
        }
    }

    // MARK: - App lifecycle

    @objc private func appDidEnterBackground() {
        isInBackground = true
        switch phase {
        case .recording:
            // Finish and save the clip that was being recorded. No auto-restart on return.
            beginBackgroundTaskIfNeeded()
            stopRecording()
        case .stopping:
            beginBackgroundTaskIfNeeded()
            wantsRecording = false
        case .starting:
            stopRecording()
        case .idle:
            wantsRecording = false
        }
    }

    @objc private func appDidBecomeActive() {
        isInBackground = false
    }

    private func beginBackgroundTaskIfNeeded() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "RadarBrowser.FinishRecording") { [weak self] in
            DispatchQueue.main.async { self?.finishBackgroundTask() }
        }
    }

    private func finishBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        let task = backgroundTask
        backgroundTask = .invalid
        UIApplication.shared.endBackgroundTask(task)
    }

    // MARK: - Helpers

    private func syncSelectedStyle() {
        if let raw = UserDefaults.standard.string(forKey: SignatureStyle.storageKey),
           let style = SignatureStyle(rawValue: raw) {
            selectedStyle = style
        } else {
            selectedStyle = .defaultStyle
        }
    }

    private func updatePublished() {
        let recording = phase == .recording
        if isRecording != recording { isRecording = recording }
        let busy = phase == .starting || phase == .stopping
        if isBusy != busy { isBusy = busy }
    }

    private func newRecordingURL() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RadarBrowserRecordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("Recording-\(UUID().uuidString).mov")
    }

    private var recordingsDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Recordings", isDirectory: true)
    }

    private static func fileStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
        return formatter.string(from: Date())
    }
}

extension RecorderController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        let finishedOK: Bool
        if let error {
            let nsError = error as NSError
            finishedOK = (nsError.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) ?? false
        } else {
            finishedOK = true
        }
        DispatchQueue.main.async { [weak self] in
            self?.recordingDidFinish(at: outputFileURL, finishedOK: finishedOK, error: error)
        }
    }
}
