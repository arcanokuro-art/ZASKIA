// Platform PDF decoding only. Chunking, ranking and citations remain in Rust.
import Foundation
import PDFKit

enum ZaskiaPdfError: Error { case invalidFile, protectedOrDamaged, tooMuchText }
enum ZaskiaPdfText {
  static func extract(path: String) throws -> [String] {
    let url = URL(fileURLWithPath: path)
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true, let size = values.fileSize, size <= 10 * 1024 * 1024 else {
      throw ZaskiaPdfError.invalidFile
    }
    guard let document = PDFDocument(url: url), !document.isLocked else {
      throw ZaskiaPdfError.protectedOrDamaged
    }
    var pages: [String] = []
    var characters = 0
    for index in 0..<min(document.pageCount, 100) {
      let text = document.page(at: index)?.string ?? ""
      characters += text.utf16.count
      guard characters <= 1_000_000 else { throw ZaskiaPdfError.tooMuchText }
      pages.append(text)
    }
    return pages
  }
}
