import AVFoundation
import Combine
import Photos
import UIKit

/// Records while the browser is in TOR mode. Nothing is shown on screen for it.
///
/// - Signature Style X (the default) uses the back camera, O uses the front camera.
/// - API Vulkan (the default) records video + audio: 4K at 60 fps first, then 4K at 30 fps,
///   then the best format the camera offers.
/// - API Java records audio only.
/// - The flashlight/torch is forced off once while the camera is configured (guarded by
///   hasTorch/isTorchAvailable) and is never turned on anywhere.
/// - Leaving the app stops and saves an active recording. Coming back never starts one by itself.
///   Switching Browser away from TOR and back to TOR is the manual way to start again.
final class RecorderController: NSObject, ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var isBusy = false
    @Published private(set) var lastError: String?

    private enum Phase {
        case idle, starting, recording, stopping
    }

    private let session = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let sessionQueue = DispatchQueue(label: "GoogleChrome.recorder.session")

    // Everything below is used on the main thread only.
    private var phase: Phase = .idle
    private var wantsRecording = false
    private var selectedStyle: SignatureStyle = .defaultStyle
    private var selectedAPI: RecordAPI = .defaultAPI
    private var micGranted = false
    private var startToken = 0
    private var didHandleLaunch = false
    private var isInBackground = false
    private var photoAccessRequested = false
    private var audioRecorder: AVAudioRecorder?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    // Written on sessionQueue, read on the main thread after the queue hands over.
    private var configuredStyle: SignatureStyle?
    private var configuredAPI: RecordAPI?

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
        syncSelectedSettings()
        guard browserMode == .tor else { return }
        startRecording()
    }

    /// Switching the Browser row to TOR starts recording; switching it back to Google stops and saves.
    /// After returning from the background, switching Google then TOR again is how recording restarts.
    func browserModeChanged(to mode: BrowserMode) {
        if mode == .tor {
            startRecording()
        } else {
            stopRecording()
        }
    }

    /// Signature Style X is the back camera, O is the front camera. Changing it while a camera
    /// recording is running saves the current clip and continues with the other camera.
    func signatureStyleChanged(to style: SignatureStyle) {
        selectedStyle = style
        guard selectedAPI == .vulkan, wantsRecording, phase == .recording else { return }
        beginStopping()
    }

    /// API Vulkan is video + audio, Java is audio only. Changing it while recording saves the
    /// current clip and continues with the other mode.
    func recordAPIChanged(to api: RecordAPI) {
        selectedAPI = api
        guard wantsRecording, phase == .recording else { return }
        beginStopping()
    }

    func startRecording() {
        syncSelectedSettings()
        guard !wantsRecording else { return }
        lastError = nil
        if phase == .stopping {
            // The previous clip is still being finished; continue once it is saved.
            wantsRecording = true
            return
        }
        wantsRecording = true

        if selectedAPI == .java {
            // Audio only: the camera is not opened at all.
            requestMicrophoneAccess { [weak self] granted in
                guard let self else { return }
                guard granted else {
                    self.fail("Microphone access is off. Allow the microphone for this app in Settings.")
                    return
                }
                self.micGranted = true
                self.beginAudioOnlyStart()
            }
            return
        }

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

    // MARK: - Starting

    /// Starts the next recording with whatever API is selected now.
    private func restartForCurrentSettings() {
        guard wantsRecording else { return }
        if selectedAPI == .java {
            beginAudioOnlyStart()
        } else {
            // Java may have been recording before, so camera access might not have been asked yet.
            requestCameraAccess { [weak self] granted in
                guard let self else { return }
                guard granted else {
                    self.fail("Camera access is off. Allow the camera for this app in Settings to record.")
                    return
                }
                self.beginSessionStart()
            }
        }
    }

    private func beginSessionStart() {
        guard selectedAPI == .vulkan else {
            beginAudioOnlyStart()
            return
        }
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

    private func beginAudioOnlyStart() {
        guard selectedAPI == .java, wantsRecording, phase != .recording else { return }
        startToken += 1
        phase = .starting
        isBusy = true
        updatePublished()

        // Make sure a camera session from Vulkan mode is no longer running.
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try audioSession.setActive(true)

            let url = newRecordingURL(fileExtension: "m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            guard recorder.record() else {
                fail("Could not start audio recording on this device.")
                return
            }
            audioRecorder = recorder
            phase = .recording
            isBusy = false
            updatePublished()
        } catch {
            fail("Could not start audio recording on this device.")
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
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    /// Moves to `.stopping` and finishes the current recording.
    private func beginStopping() {
        guard phase == .recording else { return }
        phase = .stopping
        isBusy = true
        updatePublished()

        if let recorder = audioRecorder {
            // AVAudioRecorder finishes writing the file before stop() returns.
            recorder.stop()
            audioRecorder = nil
            recordingDidFinish(at: recorder.url, finishedOK: true, error: nil)
            return
        }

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
        // API or Signature Style changed while the camera session was still starting up.
        let styleChanged = selectedAPI == .vulkan && configuredStyle != selectedStyle
        if configuredAPI != selectedAPI || styleChanged {
            phase = .idle
            isBusy = false
            updatePublished()
            sessionQueue.async { [session] in
                if session.isRunning { session.stopRunning() }
            }
            restartForCurrentSettings()
            return
        }

        let url = newRecordingURL(fileExtension: "mov")
        phase = .recording
        isBusy = false
        updatePublished()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    // MARK: - Camera session configuration (sessionQueue)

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
        configuredAPI = .vulkan
        return true
    }

    /// Picks 4K 60, else 4K 30, else the largest format the camera has, and forces the torch off.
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

        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.activeFormat = chosen
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            // Force the flashlight closed once per configuration, and only write to the torch
            // when the device reports one that is available and currently not already off.
            if device.hasTorch, device.isTorchAvailable, device.isTorchModeSupported(.off), device.torchMode != .off {
                device.torchMode = .off
            }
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

        let isAudioOnly = url.pathExtension.lowercased() == "m4a"
        if isAudioOnly {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } else {
            // The session is not needed while the file is saved; the next start configures it fresh.
            sessionQueue.async { [session] in
                if session.isRunning { session.stopRunning() }
            }
        }

        if finishedOK, FileManager.default.fileExists(atPath: url.path) {
            deliver(url, isAudioOnly: isAudioOnly)
        } else {
            try? FileManager.default.removeItem(at: url)
            if let error {
                lastError = "Recording stopped: \(error.localizedDescription)"
            }
            finishBackgroundTask()
        }

        if shouldRestart {
            restartForCurrentSettings()
        } else {
            wantsRecording = false
        }
    }

    /// Moves the clip into the app's Documents/Recordings. Video is then saved to Photos;
    /// audio-only files stay in Documents/Recordings. If Photos is not allowed, video stays
    /// there too. Documents is visible in the Files app for this app.
    private func deliver(_ url: URL, isAudioOnly: Bool) {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: recordingsDirectory, withIntermediateDirectories: true)
            let fileExtension = isAudioOnly ? "m4a" : "mov"
            let destination = recordingsDirectory
                .appendingPathComponent("Recording-\(Self.fileStamp()).\(fileExtension)")
            try fileManager.moveItem(at: url, to: destination)
            if isAudioOnly {
                finishBackgroundTask()
            } else {
                saveToPhotos(destination)
            }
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
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "GoogleChrome.FinishRecording") { [weak self] in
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

    private func syncSelectedSettings() {
        if let raw = UserDefaults.standard.string(forKey: SignatureStyle.storageKey),
           let style = SignatureStyle(rawValue: raw) {
            selectedStyle = style
        } else {
            selectedStyle = .defaultStyle
        }
        if let raw = UserDefaults.standard.string(forKey: RecordAPI.storageKey),
           let api = RecordAPI(rawValue: raw) {
            selectedAPI = api
        } else {
            selectedAPI = .defaultAPI
        }
    }

    private func updatePublished() {
        let recording = phase == .recording
        if isRecording != recording { isRecording = recording }
        let busy = phase == .starting || phase == .stopping
        if isBusy != busy { isBusy = busy }
    }

    private func newRecordingURL(fileExtension: String) -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GoogleChromeRecordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
            .appendingPathComponent("Recording-\(UUID().uuidString)")
            .appendingPathExtension(fileExtension)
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
