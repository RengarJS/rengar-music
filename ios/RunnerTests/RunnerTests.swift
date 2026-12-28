import Testing
import UniformTypeIdentifiers
@testable import Runner

struct RunnerTests {
  @Test func adapterDropPrefersScriptOverFileURL() {
    let url = UTType.fileURL.identifier
    let script = UTType.javaScript.identifier
    #expect(SourceFiles.dropType([url, script], name: "adapter.js") == script)
    #expect(SourceFiles.dropType([url], name: "adapter.JS") == url)
    #expect(SourceFiles.dropType([url], name: "cover.png") == nil)
    #expect(SourceFiles.dropType(["public.url"], name: "adapter.js") == nil)
  }
}
