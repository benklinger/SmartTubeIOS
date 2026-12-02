import SmartTubeIOSCore
import SwiftUI

// MARK: - YtcalSettingsSection
//
// Fork addition (not upstream): setup of the calendar sync, see YtcalReporter.
// The values live in their own UserDefaults keys, not in AppSettings, so the
// token stays out of settings export and iCloud sync.

struct YtcalSettingsSection: View {
    @AppStorage(YtcalReporter.Keys.url) private var url = ""
    @AppStorage(YtcalReporter.Keys.token) private var token = ""
    @AppStorage(YtcalReporter.Keys.device) private var device = ""
    @AppStorage(YtcalReporter.Keys.lastOK) private var lastOK = 0.0
    @AppStorage(YtcalReporter.Keys.lastError) private var lastError = ""
    @State private var isTesting = false

    var body: some View {
        Section {
            TextField("Webhook URL", text: $url, prompt: Text(verbatim: "https://…/phone"))
                .autocorrectionDisabled()
                #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(.URL)
                #endif
            SecureField("Token", text: $token)
            TextField("Device name", text: $device, prompt: Text(verbatim: YtcalReporter.defaultDevice))
                .autocorrectionDisabled()
            Button {
                isTesting = true
                Task {
                    await YtcalReporter.shared.sendTest()
                    isTesting = false
                }
            } label: {
                LabeledContent("Test connection") {
                    if isTesting { ProgressView() } else { Text(verbatim: status) }
                }
            }
            .disabled(isTesting || url.isEmpty || token.isEmpty)
        } header: {
            Text("Calendar sync")
        } footer: {
            Text(
                "Sends the watch time of each video to your ytcal server. Nothing is sent in Incognito or when watch history is off."
            )
        }
    }

    private var status: String {
        if !lastError.isEmpty { return lastError }
        guard lastOK > 0 else { return "" }
        let time = Date(timeIntervalSince1970: lastOK).formatted(date: .omitted, time: .shortened)
        return "OK \(time)"
    }
}
