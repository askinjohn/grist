import SwiftUI

struct SettingsView: View {
    static let sheetWidth: CGFloat = 900
    static let sheetHeight: CGFloat = 640
    @State private var selectedTab = 0
    private let tabs: [(String, String)] = [
        ("Workflow", "gearshape"),
        ("AI models", "cpu"),
        ("Templates", "doc.text"),
        ("Integrations", "link"),
        ("Search & data", "magnifyingglass"),
        ("Voice", "speaker.wave.2")
    ]
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Settings").font(.title2.weight(.semibold)).padding(.bottom, 16)
                ForEach(tabs.indices, id: \.self) { index in
                    Button { selectedTab = index } label: {
                        Label(tabs[index].0, systemImage: tabs[index].1)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                            .background(selectedTab == index ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain)
                }
                Spacer()
            }.padding(16).frame(width: 190).background(.bar)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(tabs[selectedTab].0).font(.title2.weight(.semibold))
                    Spacer()
                    HowItWorksHelp(title: "Settings · \(tabs[selectedTab].0)", points: QuernHelpContent.settings(tabs[selectedTab].0))
                }
                .padding(20).padding(.trailing, 30)
                Divider()
                Group {
                    switch selectedTab {
                    case 0: WorkflowSettingsView()
                    case 1: AIModelsSettingsView()
                    case 2: TemplatesSettingsView()
                    case 3: IntegrationsSettingsView()
                    case 4: SearchDataSettings()
                    default: ScrollView { VoiceSettingsCard().padding(20) }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }.frame(width: Self.sheetWidth, height: Self.sheetHeight)
    }
}
