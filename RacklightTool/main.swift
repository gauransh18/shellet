// racklight-tool: Racklight's control tool for a Mac. The iPhone app copies it to
// ~/Library/Application Support/Racklight/ when the user taps Install, and runs it
// over SSH (Remote Login). It never listens on the network or runs on its own.
//
// It prints the same lines as the scripts in MacCommands.swift, so the app reads
// both with one parser:
//   RLB  id  builtin  level|-1  WxH  uuid               (displays; built-in brightness)
//   RLD  n  value|-1  max  name  uuid  volume|-1  max   (monitors over DDC)
//   RL   id  current  hasVolume  name                   (sound outputs)
//
// Commands:
//   version
//   displays
//   brightness set <display id> <0…1>
//   ddc <display uuid> get|set luminance|volume [value]
//   audio list
//   audio set <device id>

import Foundation

/// Bumped whenever the commands or their output change; the app reinstalls when the
/// Mac's copy is older.
let toolVersion = 1

let args = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

switch args.first {
case "version":
    print("racklight-tool \(toolVersion)")

case "displays":
    Displays.list()

case "brightness":
    guard args.count == 4, args[1] == "set", let id = UInt32(args[2]), let level = Float(args[3]) else {
        fail("usage: racklight-tool brightness set <display id> <0…1>")
    }
    print(BuiltInBrightness.set(id, level) ? "ok" : "error")

case "ddc":
    guard args.count >= 4, let control = DDC.Control(args[3]) else {
        fail("usage: racklight-tool ddc <display uuid> get|set luminance|volume [value]")
    }
    guard let monitor = DDC.monitors().first(where: { $0.uuid == args[1].uppercased() }) else {
        fail("No monitor with that UUID answers DDC.")
    }
    switch args[2] {
    case "get":
        guard let reading = DDC.read(control, from: monitor) else { fail("The monitor didn't answer.") }
        print(reading.current)
    case "max":
        guard let reading = DDC.read(control, from: monitor) else { fail("The monitor didn't answer.") }
        print(reading.max)
    case "set":
        guard args.count == 5, let value = Int(args[4]), value >= 0 else { fail("usage: … set <control> <value>") }
        guard DDC.write(control, value: value, to: monitor) else { fail("The monitor didn't take it.") }
        print("Writing \(value)")
    default:
        fail("usage: racklight-tool ddc <display uuid> get|set luminance|volume [value]")
    }

case "audio":
    if args.count == 3, args[1] == "set", let id = UInt32(args[2]) {
        print("#swift")
        print(Audio.setDefaultOutput(id) ? "ok" : "error")
    } else {
        print("#swift")
        Audio.list()
    }

default:
    fail("racklight-tool \(toolVersion): version | displays | brightness set | ddc | audio list | audio set")
}
