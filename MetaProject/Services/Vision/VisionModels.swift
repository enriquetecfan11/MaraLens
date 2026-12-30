import CoreGraphics
import Foundation

// Modelos de resultado del análisis de imagen. Sin dependencias de UI ni del SDK Meta DAT.
// Todas las regiones están normalizadas (0…1) con origen arriba a la izquierda.

nonisolated enum AnalysisCategory: String, CaseIterable, Sendable, Hashable {
    case scene, objects, text, codes
}

nonisolated struct ClassificationResult: Identifiable, Sendable, Hashable {
    let id = UUID()
    let label: String
    let confidence: Float
}

nonisolated struct DetectedObject: Identifiable, Sendable, Hashable {
    let id = UUID()
    let label: String
    let confidence: Float
    let region: CGRect
}

nonisolated struct RecognizedTextBlock: Identifiable, Sendable, Hashable {
    let id = UUID()
    let text: String
    let confidence: Float
    let region: CGRect
}

nonisolated struct DetectedCode: Identifiable, Sendable, Hashable {
    let id = UUID()
    /// Contenido decodificado; nil si el código se localizó pero no se pudo leer.
    let payload: String?
    /// Tipo legible: «QR», «EAN-13», «Code 128»…
    let symbology: String
    let confidence: Float
    let region: CGRect
}

/// Resultado completo del análisis. Una categoría que falla no invalida las demás.
nonisolated struct ImageAnalysis: Sendable {
    var scene: [ClassificationResult] = []
    var objects: [DetectedObject] = []
    var text: [RecognizedTextBlock] = []
    var codes: [DetectedCode] = []
    /// Motivo del fallo por categoría (modelo no disponible, error de Vision…).
    var failures: [AnalysisCategory: String] = [:]
    var duration: Duration = .zero
    /// Proveedor que generó el análisis, p. ej. «Apple Vision + Core ML (local)».
    var provider: String = ""

    var isEmpty: Bool { scene.isEmpty && objects.isEmpty && text.isEmpty && codes.isEmpty }
    var allFailed: Bool { failures.count == AnalysisCategory.allCases.count }

    /// Texto reconocido, una línea por bloque, en orden de lectura.
    var fullText: String { text.map(\.text).joined(separator: "\n") }
}
