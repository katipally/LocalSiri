import AppKit
import IOKit.ps
import FoundationModels

struct SystemInfoTool: Tool {
    let name = "getSystemInfo"
    let description = "Retrieves current system information. Use this for: current time, current date, battery level, or clipboard contents."

    @Generable
    struct Arguments {
        @Guide(description: "What to retrieve: 'time' for current time, 'date' for today's date, 'battery' for battery level, 'clipboard' for clipboard contents")
        var infoType: InfoType

        @Generable
        enum InfoType: String {
            case time, date, battery, clipboard
        }
    }

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        switch arguments.infoType {
        case .time:
            return DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
        case .date:
            return DateFormatter.localizedString(from: Date(), dateStyle: .full, timeStyle: .none)
        case .battery:
            return batteryInfo()
        case .clipboard:
            return await MainActor.run {
                NSPasteboard.general.string(forType: .string) ?? "The clipboard is currently empty."
            }
        }
    }

    private func batteryInfo() -> String {
        let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in sources {
            let info = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any]
            if let capacity = info?[kIOPSCurrentCapacityKey] as? Int,
               let isCharging = info?[kIOPSIsChargingKey] as? Bool {
                let status = isCharging ? "charging" : "on battery"
                return "Battery is at \(capacity)%, \(status)."
            }
        }
        return "Battery information is not available on this device."
    }
}
