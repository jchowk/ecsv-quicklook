// ecsv2html: render an ECSV file with the same code the Quick Look extension uses.
// Usage: ecsv2html input.ecsv [output.html] [maxRows]
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: ecsv2html input.ecsv [output.html] [maxRows]\n".data(using: .utf8)!)
    exit(2)
}
let url = URL(fileURLWithPath: args[1])
let maxRows = args.count >= 4 ? Int(args[3]) ?? 2000 : 2000
let t0 = Date()
let html: String
do {
    let table = try ECSVReader.read(url: url, maxRows: maxRows)
    if let e = table.headerError { FileHandle.standardError.write("header warning: \(e)\n".data(using: .utf8)!) }
    html = HTMLRenderer.render(table, fileName: url.lastPathComponent)
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}
if args.count >= 3 {
    try html.write(toFile: args[2], atomically: true, encoding: .utf8)
} else {
    print(html)
}
FileHandle.standardError.write(String(format: "rendered in %.3f s\n", Date().timeIntervalSince(t0)).data(using: .utf8)!)
