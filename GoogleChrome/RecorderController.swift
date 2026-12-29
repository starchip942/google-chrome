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
/// - A fresh launch always starts recording (Browser is set to TOR at launch).
/// - Leaving the app stops and saves an active recording and puts Browser back on Google.
///   Coming back to an already running app never starts a recording by itself; choosing TOR
///   again is what starts the next one.
/// - Starts that fail transiently are retried a few times, and files left in the temporary
///   folder by a killed process are recovered at the next launch.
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
    private var failureCount = 0
    private var didHandleLaunch = false
    private var isInBackground = false
    private var photoAccessRequested = false
    private var photoModeActive = false
    private var discardCurrentRecording = false
    private var audioRecorder: AVAudioRecorder?
    private var activeMovieURL: URL?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var startWatchdog: DispatchWorkItem?
    private var stopWatchdog: DispatchWorkItem?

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

    /// Called once when the browser first appears on a fresh launch. Always starts recording.
    func handleLaunch() {
        guard !didHandleLaunch else { return }
        didHandleLaunch = true
        recoverOrphanedRecordings()
        syncSelectedSettings()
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
        guard !photoModeActive, selectedAPI == .vulkan, wantsRecording, phase == .recording else { return }
        beginStopping()
    }

    /// API Vulkan is video + audio, Java is audio only. Changing it while recording saves the
    /// current clip and continues with the other mode.
    func recordAPIChanged(to api: RecordAPI) {
        selectedAPI = api
        guard !photoModeActive, wantsRecording, phase == .recording else { return }
        beginStopping()
    }

    /// Photo mode records the best available quality with the front camera (Signature Style O),
    /// ignoring whichever Signature Style / API rows are selected. Any clip already recording is
    /// saved first, then recording continues with the front camera.
    func startPhotoModeRecording() {
        syncSelectedSettings()
        photoModeActive = true
        failureCount = 0
        lastError = nil
        switch phase {
        case .stopping:
            wantsRecording = true
        case .recording:
            wantsRecording = true
            beginStopping()
        case .starting:
            wantsRecording = true
        case .idle:
            wantsRecording = true
            requestPermissionsAndStart()
        }
    }

    /// Leaves photo mode, stopping and saving the current clip normally.
    func finishPhotoModeRecordingForSave() {
        photoModeActive = false
        stopRecording()
    }

    /// Leaves photo mode, stopping the current clip without saving it (used before picking
    /// another photo). A fresh startPhotoModeRecording() call records the new photo.
    func cancelPhotoModeRecording() {
        photoModeActive = false
        wantsRecording = false
        switch phase {
        case .recording:
            discardCurrentRecording = true
            beginStopping()
        case .starting:
            stopRecording()
        case .stopping:
            discardCurrentRecording = true
        case .idle:
            break
        }
    }

    func startRecording() {
        syncSelectedSettings()
        guard !wantsRecording else { return }
        lastError = nil
        failureCount = 0
        if phase == .stopping {
            // The previous clip is still being finished; continue once it is saved.
            wantsRecording = true
            return
        }
        wantsRecording = true
        requestPermissionsAndStart()
    }

    func stopRecording() {
        wantsRecording = false
        switch phase {
        case .recording:
            beginStopping()
        case .starting:
            startToken += 1
            disarmWatchdogs()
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

    /// Asks for whatever the selected API needs, then starts. Re-checks the intent after every
    /// permission callback so a stop or a trip to the background during a prompt is respected.
    private func requestPermissionsAndStart() {
        guard wantsRecording, !isInBackground else { return }

        if effectiveAPI == .java {
            // Audio only: the camera is not opened at all.
            requestMicrophoneAccess { [weak self] granted in
                guard let self, self.wantsRecording, !self.isInBackground else { return }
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
            guard let self, self.wantsRecording, !self.isInBackground else { return }
            guard granted else {
                self.fail("Camera access is off. Allow the camera for this app in Settings to record.")
                return
            }
            self.requestMicrophoneAccess { micGranted in
                guard self.wantsRecording, !self.isInBackground else { return }
                self.micGranted = micGranted
                self.requestPhotoAccessIfNeeded()
                self.beginSessionStart()
            }
        }
    }

    /// Photo mode always uses the front camera and video + audio; otherwise the settings rows win.
    private var effectiveStyle: SignatureStyle {
        photoModeActive ? .o : selectedStyle
    }

    private var effectiveAPI: RecordAPI {
        photoModeActive ? .vulkan : selectedAPI
    }

    /// Starts the next recording with whatever API is selected now.
    private func restartForCurrentSettings() {
        guard wantsRecording, !isInBackground, phase == .idle else { return }
        if effectiveAPI == .java {
            beginAudioOnlyStart()
        } else {
            // Java may have been recording before, so camera access might not have been asked yet.
            requestCameraAccess { [weak self] granted in
                guard let self, self.wantsRecording, !self.isInBackground else { return }
                guard granted else {
                    self.fail("Camera access is off. Allow the camera for this app in Settings to record.")
                    return
                }
                self.beginSessionStart()
            }
        }
    }

    private func beginSessionStart() {
        guard effectiveAPI == .vulkan else {
            beginAudioOnlyStart()
            return
        }
        guard wantsRecording, !isInBackground, phase == .idle else { return }
        startToken += 1
        let token = startToken
        phase = .starting
        isBusy = true
        updatePublished()
        armStartWatchdog(token: token)

        let style = effectiveStyle
        let includeAudio = micGranted
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let ready = self.configureSession(style: style, includeAudio: includeAudio)
            guard ready else {
                DispatchQueue.main.async { self.sessionFailed(token: token) }
                return
            }
            self.session.startRunning()
            if self.session.isRunning {
                DispatchQueue.main.async { self.sessionDidStart(token: token) }
            } else {
                DispatchQueue.main.async { self.sessionFailed(token: token) }
            }
        }
    }

    private func beginAudioOnlyStart() {
        guard effectiveAPI == .java, wantsRecording, !isInBackground, phase == .idle else { return }
        startToken += 1
        let token = startToken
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
                try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
                scheduleRetryOrFail("Could not start audio recording on this device.")
                return
            }
            audioRecorder = recorder
            phase = .recording
            isBusy = false
            updatePublished()
        } catch {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            scheduleRetryOrFail("Could not start audio recording on this device.")
        }
    }

    private func sessionFailed(token: Int) {
        guard token == startToken else { return }
        disarmWatchdogs()
        scheduleRetryOrFail("Could not start the camera on this device.")
    }

    /// Retries a failed start a few times before giving up. Used for transient start failures.
    private func scheduleRetryOrFail(_ message: String) {
        guard wantsRecording, !isInBackground else { return }
        failureCount += 1
        guard failureCount <= 3 else {
            fail(message)
            return
        }
        startToken += 1
        let token = startToken
        phase = .idle
        isBusy = false
        updatePublished()
        let delay = 0.5 * Double(failureCount)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.startToken == token, self.wantsRecording,
                  !self.isInBackground, self.phase == .idle else { return }
            self.restartForCurrentSettings()
        }
    }

    private func fail(_ message: String) {
        wantsRecording = false
        startToken += 1
        disarmWatchdogs()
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

        armStopWatchdog()
        sessionQueue.async { [weak self] in
            guard let self, self.movieOutput.isRecording else { return }
            self.movieOutput.stopRecording()
        }
    }

    private func sessionDidStart(token: Int) {
        guard token == startToken else { return }
        disarmWatchdogs()
        guard wantsRecording, !isInBackground else {
            phase = .idle
            isBusy = false
            updatePublished()
            sessionQueue.async { [session] in
                if session.isRunning { session.stopRunning() }
            }
            return
        }
        // API or Signature Style changed while the camera session was still starting up.
        let styleChanged = effectiveAPI == .vulkan && configuredStyle != effectiveStyle
        if configuredAPI != effectiveAPI || styleChanged {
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
        activeMovieURL = url
        phase = .recording
        isBusy = false
        updatePublished()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    // MARK: - Watchdogs

    private func armStartWatchdog(token: Int) {
        startWatchdog?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.startToken == token, self.phase == .starting else { return }
            self.disarmWatchdogs()
            self.phase = .idle
            self.isBusy = false
            self.updatePublished()
            self.sessionQueue.async { [session = self.session] in
                if session.isRunning { session.stopRunning() }
            }
            self.scheduleRetryOrFail("Could not start the camera on this device.")
        }
        startWatchdog = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: item)
    }

    /// If the movie output never reports that it finished, nudge it once and then give up on
    /// the stuck stop so the recorder can be used again. Any left-over file is recovered on the
    /// next launch.
    private func armStopWatchdog() {
        stopWatchdog?.cancel()
        let token = startToken
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.phase == .stopping, self.startToken == token else { return }
            self.sessionQueue.async { [weak self] in
                guard let self, self.phase == .stopping else { return }
                if self.movieOutput.isRecording { self.movieOutput.stopRecording() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
                guard let self, self.phase == .stopping, self.startToken == token else { return }
                self.stopWatchdog = nil
                self.phase = .idle
                self.isBusy = false
                self.updatePublished()
                self.sessionQueue.async { [session = self.session] in
                    if session.isRunning { session.stopRunning() }
                }
                self.finishBackgroundTask()
                if self.wantsRecording, !self.isInBackground {
                    self.restartForCurrentSettings()
                } else {
                    self.wantsRecording = false
                }
            }
        }
        stopWatchdog = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: item)
    }

    private func disarmWatchdogs() {
        startWatchdog?.cancel()
        startWatchdog = nil
        stopWatchdog?.cancel()
        stopWatchdog = nil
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
        // A callback from an earlier movie that arrives after a watchdog reset must not disturb
        // a newer recording; just save whatever is usable and move on.
        if url.pathExtension.lowercased() == "mov", let active = activeMovieURL, active != url {
            if finishedOK, FileManager.default.fileExists(atPath: url.path) {
                deliver(url, isAudioOnly: false)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
            return
        }
        if url.pathExtension.lowercased() == "mov" { activeMovieURL = nil }
        let shouldRestart = wantsRecording && !isInBackground
        let discard = discardCurrentRecording
        discardCurrentRecording = false
        disarmWatchdogs()
        if finishedOK { failureCount = 0 }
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

        if discard {
            // Photo mode is being replaced by another photo: drop this clip without saving it.
            try? FileManager.default.removeItem(at: url)
            finishBackgroundTask()
            if shouldRestart {
                restartForCurrentSettings()
            } else {
                wantsRecording = false
            }
            return
        }

        var delivered = false
        if finishedOK, FileManager.default.fileExists(atPath: url.path) {
            deliver(url, isAudioOnly: isAudioOnly)
            delivered = true
        } else {
            try? FileManager.default.removeItem(at: url)
            if let error {
                lastError = "Recording stopped: \(error.localizedDescription)"
            }
            finishBackgroundTask()
        }

        if shouldRestart {
            if delivered {
                // Intentional restart (Signature Style or API changed): continue right away.
                restartForCurrentSettings()
            } else {
                // The start itself failed: retry a few times before giving up.
                scheduleRetryOrFail("Could not start recording on this device.")
            }
        } else {
            wantsRecording = false
        }
    }

    /// Moves the clip into the app's Documents/Recordings. Video is then saved to Photos;
    /// audio-only files stay in Documents/Recordings. If Photos is not allowed, video stays
    /// there too. Documents is visible in the Files app for this app.
    private func deliver(_ url: URL, isAudioOnly: Bool, allowPhotoPrompt: Bool = true) {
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
                saveToPhotos(destination, allowPrompt: allowPhotoPrompt)
            }
        } catch {
            try? fileManager.removeItem(at: url)
            lastError = "Could not save the recording."
            finishBackgroundTask()
        }
    }

    /// Anything still sitting in the temporary recordings folder was left behind by a process
    /// that was killed before it could finish saving. Move it somewhere permanent at launch.
    /// Photos access is not prompted here so it cannot race the camera/microphone prompts.
    private func recoverOrphanedRecordings() {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appendingPathComponent("GoogleChromeRecordings", isDirectory: true)
        guard let urls = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for url in urls {
            let fileExtension = url.pathExtension.lowercased()
            guard fileExtension == "mov" || fileExtension == "m4a" else { continue }
            deliver(url, isAudioOnly: fileExtension == "m4a", allowPhotoPrompt: false)
        }
    }

    private func saveToPhotos(_ url: URL, allowPrompt: Bool = true) {
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited:
            writeToPhotos(url)
        case .notDetermined where allowPrompt:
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
        // Also make sure the persisted Browser value is Google even if SwiftUI has not run its
        // scenePhase handler yet.
        UserDefaults.standard.set(BrowserMode.google.rawValue, forKey: BrowserMode.storageKey)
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
