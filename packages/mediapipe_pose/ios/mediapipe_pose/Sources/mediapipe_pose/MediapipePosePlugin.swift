import AVFoundation
import Flutter
import MediaPipeTasksVision
import UIKit

/// Method-channel bridge to Google's MediaPipe Pose Landmarker: the iOS
/// twin of the Android plugin, with the same channel, methods and replies.
///
/// All model work runs on one serial queue (the landmarker is not
/// thread-safe and VIDEO mode needs frames in order); replies go back on
/// the main thread as Flutter requires.
public final class MediapipePosePlugin: NSObject, FlutterPlugin {
    private static let channelName = "qispine/mediapipe_pose"

    private let registrar: FlutterPluginRegistrar
    private let worker = DispatchQueue(label: "qispine.mediapipe_pose", qos: .userInitiated)
    // Touched only on [worker].
    private var sessions: [Int: PoseSession] = [:]
    private var analyses: [Int: VideoAnalysis] = [:]
    private var nextHandle = 1

    private init(registrar: FlutterPluginRegistrar) {
        self.registrar = registrar
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(MediapipePosePlugin(registrar: registrar), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        let work: () throws -> Any
        switch call.method {
        case "open": work = { try self.open(args) }
        case "detect": work = { try self.detect(args) }
        case "close": work = { self.close(args) }
        case "openVideo": work = { try self.openVideo(args) }
        case "analyseFrames": work = { try self.analyseFrames(args) }
        case "closeVideo": work = { self.closeVideo(args) }
        default:
            result(FlutterMethodNotImplemented)
            return
        }
        worker.async {
            do {
                let value = try work()
                DispatchQueue.main.async { result(value) }
            } catch {
                NSLog("MediapipePose: \(call.method) failed: \(error)")
                let detail = "\(type(of: error)): \(error.localizedDescription)"
                DispatchQueue.main.async {
                    result(FlutterError(code: "mediapipe-pose", message: detail, details: nil))
                }
            }
        }
    }

    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
        worker.async {
            self.sessions.removeAll()
            self.analyses.removeAll()
        }
    }

    // MARK: - Live frames

    private func open(_ args: [String: Any]) throws -> Int {
        let handle = nextHandle
        nextHandle += 1
        sessions[handle] = PoseSession(landmarker: try createLandmarker(args))
        return handle
    }

    private func detect(_ args: [String: Any]) throws -> [String: Any] {
        guard let session = sessions[try requireInt(args, "handle")] else {
            throw PoseError("Unknown or closed pose handle")
        }
        let frame = I420Frame(
            width: try requireInt(args, "width"),
            height: try requireInt(args, "height"),
            y: try requireBytes(args, "y"),
            u: try requireBytes(args, "u"),
            v: try requireBytes(args, "v"),
            yStride: try requireInt(args, "yStride"),
            uStride: try requireInt(args, "uStride"),
            vStride: try requireInt(args, "vStride"),
            rotation: (args["rotation"] as? NSNumber)?.intValue ?? 0
        )
        return try session.detect(frame, timestampMs: try requireInt(args, "timestampMs"))
    }

    private func close(_ args: [String: Any]) -> NSNull {
        if let handle = (args["handle"] as? NSNumber)?.intValue {
            sessions.removeValue(forKey: handle)
        }
        return NSNull()
    }

    // MARK: - Whole video files (the test lab's reference pass)

    private func openVideo(_ args: [String: Any]) throws -> [String: Any] {
        guard let path = args["path"] as? String else { throw PoseError("path is required") }
        let analysis = try VideoAnalysis(path: path, landmarker: try createLandmarker(args))
        let handle = nextHandle
        nextHandle += 1
        analyses[handle] = analysis
        return ["handle": handle, "frameCount": analysis.frameCount, "durationMs": analysis.durationMs]
    }

    private func analyseFrames(_ args: [String: Any]) throws -> [[String: Any]] {
        guard let analysis = analyses[try requireInt(args, "handle")] else {
            throw PoseError("Unknown or closed video handle")
        }
        let start = (args["start"] as? NSNumber)?.intValue ?? 0
        let count = (args["count"] as? NSNumber)?.intValue ?? 1
        return analysis.analyse(start: start, count: count)
    }

    private func closeVideo(_ args: [String: Any]) -> NSNull {
        if let handle = (args["handle"] as? NSNumber)?.intValue {
            analyses.removeValue(forKey: handle)
        }
        return NSNull()
    }

    // MARK: - Helpers

    /// A landmarker for the call's model, processor and confidence.
    private func createLandmarker(_ args: [String: Any]) throws -> PoseLandmarker {
        guard let modelAsset = args["modelAsset"] as? String else {
            throw PoseError("modelAsset is required")
        }
        let key = registrar.lookupKey(forAsset: modelAsset)
        guard let modelPath = Bundle.main.path(forResource: key, ofType: nil) else {
            throw PoseError("Model asset not found: \(modelAsset)")
        }
        let minConfidence = (args["minConfidence"] as? NSNumber)?.floatValue ?? 0.5

        let options = PoseLandmarkerOptions()
        options.baseOptions.modelAssetPath = modelPath
        options.baseOptions.delegate = (args["delegate"] as? String) == "gpu" ? .GPU : .CPU
        options.runningMode = .video
        options.numPoses = 1
        options.minPoseDetectionConfidence = minConfidence
        options.minPosePresenceConfidence = minConfidence
        options.minTrackingConfidence = minConfidence
        return try PoseLandmarker(options: options)
    }

    private func requireInt(_ args: [String: Any], _ key: String) throws -> Int {
        guard let value = args[key] as? NSNumber else { throw PoseError("\(key) is required") }
        return value.intValue
    }

    private func requireBytes(_ args: [String: Any], _ key: String) throws -> Data {
        guard let value = args[key] as? FlutterStandardTypedData else {
            throw PoseError("\(key) is required")
        }
        return value.data
    }
}

private struct PoseError: LocalizedError {
    init(_ message: String) { errorDescription = message }
    let errorDescription: String?
}

private struct I420Frame {
    let width: Int
    let height: Int
    let y: Data
    let u: Data
    let v: Data
    let yStride: Int
    let uStride: Int
    let vStride: Int
    /// Clockwise rotation that shows the frame upright (0/90/180/270).
    let rotation: Int
}

/// Values per landmark in a reply: x, y, z, visibility.
private let valuesPerLandmark = 4

/// Landmarks of a result as 33 × (x, y, z, visibility), or null.
private func flatten(_ result: PoseLandmarkerResult) -> Any {
    guard let points = result.landmarks.first else { return NSNull() }
    var values = [Float]()
    values.reserveCapacity(points.count * valuesPerLandmark)
    for point in points {
        values += [point.x, point.y, point.z, point.visibility?.floatValue ?? 0]
    }
    return FlutterStandardTypedData(float32: values.withUnsafeBufferPointer { Data(buffer: $0) })
}

private func millisecondsSince(_ start: CFTimeInterval) -> Int {
    Int(((CACurrentMediaTime() - start) * 1000).rounded())
}

/// One landmarker plus the reusable pixel buffer for its frame size.
private final class PoseSession {
    private let landmarker: PoseLandmarker
    private var pixelBuffer: CVPixelBuffer?
    private var lastTimestampMs = Int.min

    init(landmarker: PoseLandmarker) {
        self.landmarker = landmarker
    }

    func detect(_ frame: I420Frame, timestampMs: Int) throws -> [String: Any] {
        let startedAt = CACurrentMediaTime()
        let image = try uprightImage(frame)
        let convertMs = millisecondsSince(startedAt)
        // VIDEO mode rejects timestamps that do not increase.
        let timestamp = lastTimestampMs == Int.min ? timestampMs : max(timestampMs, lastTimestampMs + 1)
        lastTimestampMs = timestamp
        // Synchronous: the pixel buffer is free to reuse once this returns.
        let result = try landmarker.detect(
            videoFrame: try MPImage(pixelBuffer: image),
            timestampInMilliseconds: timestamp
        )
        return [
            "imageWidth": CVPixelBufferGetWidth(image),
            "imageHeight": CVPixelBufferGetHeight(image),
            "inferenceMs": millisecondsSince(startedAt),
            "convertMs": convertMs,
            "landmarks": flatten(result),
        ]
    }

    /// I420 → upright BGRA at half size, like Android: the model's input is
    /// 256×256, so full resolution would only cost time, and halving lines
    /// each output pixel up with exactly one chroma sample.
    private func uprightImage(_ frame: I420Frame) throws -> CVPixelBuffer {
        let sourceWidth = frame.width / 2
        let sourceHeight = frame.height / 2
        guard sourceWidth > 0, sourceHeight > 0 else { throw PoseError("Empty frame") }
        guard frame.y.count >= (frame.height - 1) * frame.yStride + frame.width,
              frame.u.count >= (sourceHeight - 1) * frame.uStride + sourceWidth,
              frame.v.count >= (sourceHeight - 1) * frame.vStride + sourceWidth
        else { throw PoseError("Frame planes are smaller than their size says") }

        let isSideways = frame.rotation == 90 || frame.rotation == 270
        let outWidth = isSideways ? sourceHeight : sourceWidth
        let outHeight = isSideways ? sourceWidth : sourceHeight
        let buffer = try reusableBuffer(width: outWidth, height: outHeight)

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else {
            throw PoseError("No pixel buffer memory")
        }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)

        // Like Android's I420Converter: read the source row by row and move
        // the destination by fixed steps for the rotation (in bytes here,
        // since rows may be padded). Source (sx, sy) lands at
        // start + sx·stepX + sy·stepY.
        let pixel = 4
        let (start, stepX, stepY): (Int, Int, Int)
        switch frame.rotation {
        case 90: (start, stepX, stepY) = ((sourceHeight - 1) * pixel, bytesPerRow, -pixel)
        case 180: (start, stepX, stepY) = ((sourceHeight - 1) * bytesPerRow + (sourceWidth - 1) * pixel, -pixel, -bytesPerRow)
        case 270: (start, stepX, stepY) = ((sourceWidth - 1) * bytesPerRow, -bytesPerRow, pixel)
        default: (start, stepX, stepY) = (0, pixel, bytesPerRow)
        }

        frame.y.withUnsafeBytes { (yBytes: UnsafeRawBufferPointer) in
            frame.u.withUnsafeBytes { (uBytes: UnsafeRawBufferPointer) in
                frame.v.withUnsafeBytes { (vBytes: UnsafeRawBufferPointer) in
                    let y = yBytes.bindMemory(to: UInt8.self)
                    let u = uBytes.bindMemory(to: UInt8.self)
                    let v = vBytes.bindMemory(to: UInt8.self)
                    for sourceY in 0..<sourceHeight {
                        let yRow = sourceY * 2 * frame.yStride
                        let uRow = sourceY * frame.uStride
                        let vRow = sourceY * frame.vStride
                        var offset = start + sourceY * stepY
                        for sourceX in 0..<sourceWidth {
                            let c = Self.lumaTerm[Int(y[yRow + sourceX * 2])]
                            let cb = Int(u[uRow + sourceX])
                            let cr = Int(v[vRow + sourceX])
                            let out = base + offset
                            out[0] = clampToByte((c + Self.blueFromCb[cb]) >> 8)
                            out[1] = clampToByte((c + Self.greenFromCb[cb] + Self.greenFromCr[cr]) >> 8)
                            out[2] = clampToByte((c + Self.redFromCr[cr]) >> 8)
                            out[3] = 255
                            offset += stepX
                        }
                    }
                }
            }
        }
        return buffer
    }

    // BT.601 limited range, same integer maths as Android: 298·(Y−16) with
    // the rounding (+128) folded in, and the chroma terms of each channel.
    private static let lumaTerm = (0..<256).map { 298 * ($0 - 16) + 128 }
    private static let redFromCr = (0..<256).map { 409 * ($0 - 128) }
    private static let greenFromCb = (0..<256).map { -100 * ($0 - 128) }
    private static let greenFromCr = (0..<256).map { -208 * ($0 - 128) }
    private static let blueFromCb = (0..<256).map { 516 * ($0 - 128) }

    private func clampToByte(_ value: Int) -> UInt8 {
        UInt8(min(max(value, 0), 255))
    }

    /// Kept while the frame size stays the same; IOSurface-backed so the
    /// GPU delegate can read it without a copy.
    private func reusableBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
        if let buffer = pixelBuffer,
           CVPixelBufferGetWidth(buffer) == width,
           CVPixelBufferGetHeight(buffer) == height {
            return buffer
        }
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes, &created
        )
        guard status == kCVReturnSuccess, let buffer = created else {
            throw PoseError("Could not create a \(width)×\(height) pixel buffer (\(status))")
        }
        pixelBuffer = buffer
        return buffer
    }
}

/// Every frame of a local video, one at a time, upright at the same half
/// size the live path uses. Slow by design: it is the reference ("where
/// each joint really is") that the test lab scores live tracking against.
private final class VideoAnalysis {
    private static let fallbackFramesPerSecond: Float = 30

    let frameCount: Int
    let durationMs: Int
    private let landmarker: PoseLandmarker
    private let generator: AVAssetImageGenerator
    private var lastTimestampMs = -1

    init(path: String, landmarker: PoseLandmarker) throws {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let track = asset.tracks(withMediaType: .video).first else {
            throw PoseError("No video track in \(path)")
        }
        let seconds = CMTimeGetSeconds(asset.duration)
        let framesPerSecond = track.nominalFrameRate > 0
            ? track.nominalFrameRate
            : Self.fallbackFramesPerSecond
        durationMs = seconds.isFinite ? Int((seconds * 1000).rounded()) : 0
        frameCount = seconds.isFinite ? Int((seconds * Double(framesPerSecond)).rounded()) : 0

        // Upright (the track's own rotation applied) and exact frames.
        let upright = track.naturalSize.applying(track.preferredTransform)
        generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: abs(upright.width) / 2, height: abs(upright.height) / 2)
        self.landmarker = landmarker
    }

    func analyse(start: Int, count: Int) -> [[String: Any]] {
        let end = min(frameCount, start + count)
        guard start < end else { return [] }
        return (start..<end).compactMap(analyseFrame)
    }

    /// Null (skipped) when the frame cannot be read, like Android.
    private func analyseFrame(_ index: Int) -> [String: Any]? {
        let timeMs = frameCount > 0 ? index * durationMs / frameCount : 0
        let time = CMTime(value: CMTimeValue(timeMs), timescale: 1000)
        guard let image = try? generator.copyCGImage(at: time, actualTime: nil),
              let mpImage = try? MPImage(uiImage: UIImage(cgImage: image))
        else { return nil }
        // VIDEO mode needs increasing timestamps.
        let timestamp = max(timeMs, lastTimestampMs + 1)
        lastTimestampMs = timestamp
        guard let result = try? landmarker.detect(videoFrame: mpImage, timestampInMilliseconds: timestamp)
        else { return nil }
        return [
            "timeMs": timeMs,
            "imageWidth": image.width,
            "imageHeight": image.height,
            "landmarks": flatten(result),
        ]
    }
}
