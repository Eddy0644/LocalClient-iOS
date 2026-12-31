import Foundation
import Vision

// Inspect what the user can see, without adding a readiness hook to the app.
let request = VNRecognizeTextRequest()
request.recognitionLanguages = ["en-US"]
try VNImageRequestHandler(url: URL(fileURLWithPath: CommandLine.arguments[1])).perform([request])
let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
let normalized = text.lowercased().filter { $0.isLetter }
exit(normalized.contains(CommandLine.arguments[2]) ? 0 : 1)
