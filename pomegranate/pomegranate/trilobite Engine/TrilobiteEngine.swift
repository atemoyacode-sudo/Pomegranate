import AVFoundation
import Foundation
import Observation
import Vision

@Observable
final class TrilobiteEngine {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "Pomegranate.trilobite.session")
    private let videoQueue = DispatchQueue(label: "Pomegranate.trilobite.video")
    private let audioQueue = DispatchQueue(label: "Pomegranate.trilobite.audio")
    private let videoDelegate = TrilobiteVideoDelegate()
    private let audioDelegate = TrilobiteAudioDelegate()

    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var audioOutput: AVCaptureAudioDataOutput?
    private var lastFaceAnalysis = Date.distantPast
    private var latestFaceAnalysisID = 0
    private var smoothedAudioLevel = 0.0
    private var conversationAudioCaptureActive = false

    private(set) var snapshot = TrilobiteInputSnapshot.inactive

    init() {
        videoDelegate.onSample = { [weak self] sampleBuffer in
            self?.processVideo(sampleBuffer)
        }
        audioDelegate.onSample = { [weak self] sampleBuffer in
            self?.processAudio(sampleBuffer)
        }
        refreshPermissions()
    }

    func setCameraEnabled(_ isEnabled: Bool) {
        snapshot.cameraEnabled = isEnabled
        guard isEnabled else {
            configureSession()
            clearFace()
            return
        }

        requestCameraPermission()
    }

    func setMicrophoneEnabled(_ isEnabled: Bool) {
        snapshot.microphoneEnabled = isEnabled
        guard isEnabled else {
            configureSession()
            updateAudioLevel(0)
            return
        }

        requestMicrophonePermission()
    }

    func setAudioInputDevice(uid: String) {
        AudioInputDeviceStore.selectedDeviceUID = uid
        configureSession()
    }

    func setConversationAudioCaptureActive(_ isActive: Bool) {
        guard conversationAudioCaptureActive != isActive else {
            return
        }
        conversationAudioCaptureActive = isActive
        if isActive {
            updateAudioLevel(0)
        }
        configureSession()
    }

    func refreshAuthorizationState() {
        refreshPermissions()
        if snapshot.cameraPermission != .granted {
            snapshot.cameraEnabled = false
            clearFace()
        }
        if snapshot.microphonePermission != .granted {
            snapshot.microphoneEnabled = false
            updateAudioLevel(0)
        }
        configureSession()
    }

    private func refreshPermissions() {
        snapshot.cameraPermission = permissionState(for: AVCaptureDevice.authorizationStatus(for: .video))
        snapshot.microphonePermission = permissionState(for: AVCaptureDevice.authorizationStatus(for: .audio))
    }

    private func requestCameraPermission() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else {
                    return
                }

                Task { @MainActor [self] in
                    self.refreshPermissions()
                    if !granted {
                        self.snapshot.cameraEnabled = false
                        self.clearFace()
                    }
                    self.configureSession()
                }
            }
        } else {
            refreshPermissions()
            if snapshot.cameraPermission != .granted {
                snapshot.cameraEnabled = false
                clearFace()
            }
            configureSession()
        }
    }

    private func requestMicrophonePermission() {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                guard let self else {
                    return
                }

                Task { @MainActor [self] in
                    self.refreshPermissions()
                    if !granted {
                        self.snapshot.microphoneEnabled = false
                        self.updateAudioLevel(0)
                    }
                    self.configureSession()
                }
            }
        } else {
            refreshPermissions()
            if snapshot.microphonePermission != .granted {
                snapshot.microphoneEnabled = false
                updateAudioLevel(0)
            }
            configureSession()
        }
    }

    private func configureSession() {
        let wantsCamera = snapshot.cameraEnabled && snapshot.cameraPermission == .granted
        let wantsMicrophone = snapshot.microphoneEnabled
            && snapshot.microphonePermission == .granted
            && !conversationAudioCaptureActive
        let videoDelegate = videoDelegate
        let audioDelegate = audioDelegate
        let videoQueue = videoQueue
        let audioQueue = audioQueue

        sessionQueue.async { [session] in
            session.beginConfiguration()
            session.sessionPreset = .medium
            removeExistingInputsAndOutputs(from: session)

            if wantsCamera,
               let camera = AVCaptureDevice.default(for: .video),
               let input = try? AVCaptureDeviceInput(device: camera),
               session.canAddInput(input) {
                session.addInput(input)
            }

            if wantsCamera {
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(videoDelegate, queue: videoQueue)
                if session.canAddOutput(output) {
                    session.addOutput(output)
                }
            }

            if wantsMicrophone,
               let microphone = AudioInputDeviceStore.captureDevice(),
               let input = try? AVCaptureDeviceInput(device: microphone),
               session.canAddInput(input) {
                session.addInput(input)
            }

            if wantsMicrophone {
                let output = AVCaptureAudioDataOutput()
                output.setSampleBufferDelegate(audioDelegate, queue: audioQueue)
                if session.canAddOutput(output) {
                    session.addOutput(output)
                }
            }

            session.commitConfiguration()

            if wantsCamera || wantsMicrophone {
                if !session.isRunning {
                    session.startRunning()
                }
            } else if session.isRunning {
                session.stopRunning()
            }
        }
    }

    private func processVideo(_ sampleBuffer: CMSampleBuffer) {
        let now = Date()
        guard now.timeIntervalSince(lastFaceAnalysis) > 0.14 else {
            return
        }
        lastFaceAnalysis = now
        latestFaceAnalysisID += 1
        let analysisID = latestFaceAnalysisID

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            Task { @MainActor in
                self.clearFace(analysisID: analysisID)
            }
            return
        }

        let request = VNDetectFaceRectanglesRequest { [weak self] request, _ in
            Task { @MainActor in
                self?.handleFaceResults(request.results as? [VNFaceObservation], analysisID: analysisID)
            }
        }

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
        do {
            try handler.perform([request])
        } catch {
            Task { @MainActor in
                self.clearFace(analysisID: analysisID)
            }
        }
    }

    private func handleFaceResults(_ faces: [VNFaceObservation]?, analysisID: Int) {
        guard analysisID == latestFaceAnalysisID else {
            return
        }

        guard let face = faces?.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }) else {
            clearFace(analysisID: analysisID)
            return
        }

        let box = face.boundingBox
        let centerX = box.midX
        let centerY = box.midY
        snapshot.faceDetected = true
        snapshot.faceBoundingBox = box
        snapshot.faceArea = box.width * box.height
        snapshot.gazeX = (centerX - 0.5) * 28
        snapshot.gazeY = (0.5 - centerY) * 18
        snapshot.updatedAt = .now
    }

    private func clearFace(analysisID: Int? = nil) {
        if let analysisID, analysisID != latestFaceAnalysisID {
            return
        }

        snapshot.faceDetected = false
        snapshot.faceBoundingBox = nil
        snapshot.faceArea = 0
        snapshot.gazeX = 0
        snapshot.gazeY = 0
        snapshot.updatedAt = .now
    }

    private func processAudio(_ sampleBuffer: CMSampleBuffer) {
        guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            return
        }

        let length = CMBlockBufferGetDataLength(dataBuffer)
        guard length > 0 else {
            return
        }

        var bytes = [UInt8](repeating: 0, count: length)
        let status = CMBlockBufferCopyDataBytes(dataBuffer, atOffset: 0, dataLength: length, destination: &bytes)
        guard status == kCMBlockBufferNoErr else {
            return
        }

        let level = audioLevel(from: bytes, sampleBuffer: sampleBuffer)
        Task { @MainActor in
            self.updateAudioLevel(level)
        }
    }

    private func audioLevel(from bytes: [UInt8], sampleBuffer: CMSampleBuffer) -> Double {
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer),
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(format) else {
            return int16AudioLevel(from: bytes)
        }

        let isFloat = (description.pointee.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        if isFloat {
            return float32AudioLevel(from: bytes)
        }

        return int16AudioLevel(from: bytes)
    }

    private func float32AudioLevel(from bytes: [UInt8]) -> Double {
        bytes.withUnsafeBytes { rawBuffer in
            let samples = rawBuffer.bindMemory(to: Float32.self)
            guard !samples.isEmpty else {
                return 0
            }

            let sum = samples.reduce(0.0) { result, sample in
                result + Double(sample * sample)
            }
            return min(1, sqrt(sum / Double(samples.count)) * 4.5)
        }
    }

    private func int16AudioLevel(from bytes: [UInt8]) -> Double {
        bytes.withUnsafeBytes { rawBuffer in
            let samples = rawBuffer.bindMemory(to: Int16.self)
            guard !samples.isEmpty else {
                return 0
            }

            let sum = samples.reduce(0.0) { result, sample in
                let normalized = Double(sample) / Double(Int16.max)
                return result + normalized * normalized
            }
            return min(1, sqrt(sum / Double(samples.count)) * 5.5)
        }
    }

    private func updateAudioLevel(_ level: Double) {
        smoothedAudioLevel = smoothedAudioLevel * 0.72 + level * 0.28
        snapshot.audioLevel = smoothedAudioLevel
        snapshot.updatedAt = .now
    }

    private func permissionState(for status: AVAuthorizationStatus) -> TrilobitePermissionState {
        switch status {
        case .authorized:
            .granted
        case .denied, .restricted:
            .denied
        case .notDetermined:
            .notDetermined
        @unknown default:
            .denied
        }
    }
}

private func removeExistingInputsAndOutputs(from session: AVCaptureSession) {
    for input in session.inputs {
        session.removeInput(input)
    }

    for output in session.outputs {
        session.removeOutput(output)
    }
}

private final class TrilobiteVideoDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated(unsafe) var onSample: ((CMSampleBuffer) -> Void)?

    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        onSample?(sampleBuffer)
    }
}

private final class TrilobiteAudioDelegate: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated(unsafe) var onSample: ((CMSampleBuffer) -> Void)?

    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        onSample?(sampleBuffer)
    }
}
