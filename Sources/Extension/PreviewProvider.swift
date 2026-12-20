// PreviewProvider.swift
// Data-based Quick Look preview: Quick Look hands us the file URL and we return HTML.

import Foundation
import QuickLookUI
import UniformTypeIdentifiers

@objc(ECSVPreviewProvider)
final class ECSVPreviewProvider: QLPreviewProvider, QLPreviewingController {

    /// Rows rendered into the preview; the total row count is still reported.
    private static let maxRows = 2000

    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let url = request.fileURL
        let name = url.lastPathComponent
        let html: String
        do {
            let table = try ECSVReader.read(url: url, maxRows: Self.maxRows)
            html = HTMLRenderer.render(table, fileName: name)
        } catch {
            // Never fail the preview outright: show the error plus the start of the file
            let head = (try? String(contentsOf: url, encoding: .utf8)).map { String($0.prefix(20_000)) }
            html = HTMLRenderer.renderError(String(describing: error), fileName: name, rawText: head)
        }
        let reply = QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 1100, height: 760)) { reply in
            reply.stringEncoding = .utf8
            reply.title = name
            return Data(html.utf8)
        }
        return reply
    }
}
