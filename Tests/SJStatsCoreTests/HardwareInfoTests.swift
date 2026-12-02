import Foundation
import Testing
@testable import SJStatsCore

@Suite("机型名称")
struct HardwareInfoTests {
    @Test("从 system_profiler 的 JSON 中取 machine_name")
    func parse() {
        let json = #"{"SPHardwareDataType":[{"machine_name":"Mac Studio","machine_model":"Mac17,14"}]}"#
        #expect(HardwareInfoParser.machineName(fromJSON: Data(json.utf8)) == "Mac Studio")
    }

    @Test("字段缺失、为空或 JSON 无效时为 nil", arguments: [
        #"{"SPHardwareDataType":[{"machine_model":"Mac17,14"}]}"#,
        #"{"SPHardwareDataType":[{"machine_name":"  "}]}"#,
        #"{"SPHardwareDataType":[]}"#,
        "not json",
    ])
    func invalid(json: String) {
        #expect(HardwareInfoParser.machineName(fromJSON: Data(json.utf8)) == nil)
    }

    @Test("显示名：有机型名时用机型名，否则退回型号标识符")
    func displayName() {
        let info = SystemInfo(chipName: "Apple M5 Max", modelIdentifier: "Mac17,14", physicalMemory: 1, bootDate: nil)
        #expect(info.modelDisplayName(machineName: "Mac Studio") == "Mac Studio")
        #expect(info.modelDisplayName(machineName: nil) == "Mac17,14")
    }
}
