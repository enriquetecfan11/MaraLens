import CoreML
import Foundation
import ImageIO
import Vision

/// Contrato de un proveedor de análisis de imagen. `VisionService` es el proveedor local
/// (Apple Vision + Core ML); un futuro proveedor multimodal implementará el mismo protocolo
/// sin tocar la interfaz.
nonisolated protocol ImageAnalyzing: Sendable {
    var providerName: String { get }
    func analyze(_ image: CGImage, orientation: CGImagePropertyOrientation) async throws -> ImageAnalysis
}

nonisolated enum VisionServiceError: LocalizedError {
    case cancelled
    var errorDescription: String? { "El análisis se canceló." }
}

/// Análisis local en el dispositivo: clasificación, OCR, códigos y detección de objetos.
/// Independiente de SwiftUI, UIKit y Meta DAT. No usa red.
nonisolated final class VisionService: ImageAnalyzing {
    let providerName = "Apple Vision + Core ML (local)"

    /// Modelo Core ML de detección de objetos incluido en la app (YOLOv3-Tiny, 80 clases COCO).
    private let objectModelName: String
    private let bundle: Bundle
    private let modelCache = ModelCache()

    init(objectModelName: String = "YOLOv3TinyInt8LUT", bundle: Bundle = .main) {
        self.objectModelName = objectModelName
        self.bundle = bundle
    }

    private enum Partial: Sendable {
        case scene([ClassificationResult])
        case objects([DetectedObject])
        case text([RecognizedTextBlock])
        case codes([DetectedCode])
        case failure(AnalysisCategory, String)
    }

    /// Ejecuta las cuatro tareas en paralelo, fuera del hilo principal.
    @concurrent
    func analyze(_ image: CGImage, orientation: CGImagePropertyOrientation) async throws -> ImageAnalysis {
        let clock = ContinuousClock()
        let start = clock.now
        var result = ImageAnalysis()
        result.provider = providerName

        let partials = await withTaskGroup(of: Partial.self) { group in
            group.addTask { self.run(.scene) { try Self.classify(image, orientation) } wrap: { .scene($0) } }
            group.addTask { self.run(.text) { try Self.recognizeText(image, orientation) } wrap: { .text($0) } }
            group.addTask { self.run(.codes) { try Self.detectCodes(image, orientation) } wrap: { .codes($0) } }
            group.addTask { self.run(.objects) { try self.detectObjects(image, orientation) } wrap: { .objects($0) } }
            var all: [Partial] = []
            for await p in group { all.append(p) }
            return all
        }
        try Task.checkCancellation()

        for partial in partials {
            switch partial {
            case .scene(let v): result.scene = v
            case .objects(let v): result.objects = v
            case .text(let v): result.text = v
            case .codes(let v): result.codes = v
            case .failure(let category, let message): result.failures[category] = message
            }
        }
        result.duration = clock.now - start
        return result
    }

    private func run<T>(_ category: AnalysisCategory, _ work: () throws -> T, wrap: (T) -> Partial) -> Partial {
        if Task.isCancelled { return .failure(category, "Cancelado") }
        do { return wrap(try work()) } catch { return .failure(category, error.localizedDescription) }
    }

    // MARK: - Clasificación de escena

    private static func classify(_ image: CGImage, _ orientation: CGImagePropertyOrientation) throws -> [ClassificationResult] {
        let request = VNClassifyImageRequest()
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return (request.results ?? [])
            .filter { $0.confidence >= 0.15 }
            .sorted { $0.confidence > $1.confidence }
            .prefix(8)
            .map { ClassificationResult(label: Self.readable($0.identifier), confidence: $0.confidence) }
    }

    private static func readable(_ identifier: String) -> String {
        identifier.replacingOccurrences(of: "_", with: " ").capitalized
    }

    // MARK: - OCR

    private static func recognizeText(_ image: CGImage, _ orientation: CGImagePropertyOrientation) throws -> [RecognizedTextBlock] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        // Orden de lectura: de arriba abajo.
        return (request.results ?? [])
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { obs in
                guard let top = obs.topCandidates(1).first, !top.string.isEmpty else { return nil }
                return RecognizedTextBlock(text: top.string, confidence: top.confidence, region: Self.topLeft(obs.boundingBox))
            }
    }

    // MARK: - Códigos QR y de barras

    private static func detectCodes(_ image: CGImage, _ orientation: CGImagePropertyOrientation) throws -> [DetectedCode] {
        let request = VNDetectBarcodesRequest()
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return (request.results ?? []).map { obs in
            DetectedCode(payload: obs.payloadStringValue, symbology: Self.name(of: obs.symbology),
                         confidence: obs.confidence, region: Self.topLeft(obs.boundingBox))
        }
    }

    private static func name(of symbology: VNBarcodeSymbology) -> String {
        switch symbology {
        case .qr: "QR"
        case .microQR: "Micro QR"
        case .aztec: "Aztec"
        case .pdf417, .microPDF417: "PDF417"
        case .dataMatrix: "Data Matrix"
        case .ean13: "EAN-13"
        case .ean8: "EAN-8"
        case .upce: "UPC-E"
        case .code128: "Code 128"
        case .code39, .code39Checksum, .code39FullASCII, .code39FullASCIIChecksum: "Code 39"
        case .code93, .code93i: "Code 93"
        case .itf14, .i2of5, .i2of5Checksum: "ITF"
        case .codabar: "Codabar"
        case .gs1DataBar, .gs1DataBarExpanded, .gs1DataBarLimited: "GS1 DataBar"
        default: symbology.rawValue.replacingOccurrences(of: "VNBarcodeSymbology", with: "")
        }
    }

    // MARK: - Detección de objetos (Core ML)

    private func detectObjects(_ image: CGImage, _ orientation: CGImagePropertyOrientation) throws -> [DetectedObject] {
        let model = try modelCache.model(named: objectModelName, in: bundle)
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return (request.results as? [VNRecognizedObjectObservation] ?? [])
            .filter { $0.confidence >= 0.3 }
            .sorted { $0.confidence > $1.confidence }
            .compactMap { obs in
                guard let top = obs.labels.first else { return nil }
                return DetectedObject(label: Self.readable(top.identifier), confidence: top.confidence,
                                      region: Self.topLeft(obs.boundingBox))
            }
    }

    /// Vision usa origen abajo a la izquierda; la interfaz, arriba a la izquierda.
    private static func topLeft(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }
}

/// Carga el modelo una sola vez y lo comparte entre análisis.
private nonisolated final class ModelCache: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: VNCoreMLModel?

    struct ModelMissing: LocalizedError {
        let name: String
        var errorDescription: String? { "El modelo de detección «\(name)» no está incluido en la app." }
    }

    func model(named name: String, in bundle: Bundle) throws -> VNCoreMLModel {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        guard let url = bundle.url(forResource: name, withExtension: "mlmodelc") else { throw ModelMissing(name: name) }
        let config = MLModelConfiguration()
        config.computeUnits = .all
        let model = try VNCoreMLModel(for: MLModel(contentsOf: url, configuration: config))
        cached = model
        return model
    }
}
