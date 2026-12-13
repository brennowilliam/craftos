import Foundation
import CraftTools
import CutList

// craft tools                 -> list tool descriptors (JSON)
// craft call <tool> [file]    -> run a tool on JSON from file or stdin
// craft svg [file]            -> render_elevation, writing raw SVG
// craft cutlist [file]        -> cut_list as readable text

func readInput(_ args: ArraySlice<String>) -> Data {
    if let path = args.first { return FileManager.default.contents(atPath: path) ?? Data() }
    return FileHandle.standardInput.readDataToEndOfFile()
}

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "tools":
    let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(data: try! enc.encode(CraftToolbox.tools), encoding: .utf8)!)
case "call":
    guard let tool = args.dropFirst().first else { fail("usage: craft call <tool> [input.json]") }
    do { print(String(data: try CraftToolbox.call(tool, input: readInput(args.dropFirst(2))), encoding: .utf8)!) }
    catch { fail("\(error)") }
case "svg":
    do {
        let out = try JSONDecoder().decode(CraftToolbox.RenderOutput.self, from: CraftToolbox.call("render_elevation", input: readInput(args.dropFirst())))
        print(out.svg)
    } catch { fail("\(error)") }
case "cutlist":
    do {
        let r = try JSONDecoder().decode(CutListResult.self, from: CraftToolbox.call("cut_list", input: readInput(args.dropFirst())))
        print(CutListText.render(r))
    } catch { fail("\(error)") }
default:
    print("""
    craft – CraftOS building blocks
      craft tools                 list tools (JSON, LLM tool-use shape)
      craft call <tool> [file]    run a tool on JSON input (file or stdin)
      craft svg [file]            render an elevation SVG
      craft cutlist [file]        print a readable cut list
    """)
}
