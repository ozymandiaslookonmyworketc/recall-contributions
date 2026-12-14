import AppKit
import SwiftUI

struct MainView: View {
    @ObservedObject var model: MainModel

    var body: some View {
        Group {
            if model.firstRun {
                FirstRunView(model: model)
            } else {
                NavigationSplitView {
                    List(selection: $model.page) {
                        Label("Home", systemImage: "house").tag(MainModel.Page.home)
                        Label {
                            Text("Settings")
                        } icon: {
                            Image(systemName: model.hasFailures ? "exclamationmark.triangle.fill" : "gearshape")
                                .foregroundStyle(model.hasFailures ? Color.orange : Color.accentColor)
                        }
                        .badge(model.unseenNotes.count)
                        .tag(MainModel.Page.settings)
                    }
                    .navigationSplitViewColumnWidth(min: 140, ideal: 160, max: 200)
                    .toolbar(removing: .sidebarToggle)
                } detail: {
                    ScrollView {
                        Group {
                            switch model.page {
                            case .home: HomeView(model: model)
                            case .settings: SettingsPage(model: model)
                            }
                        }
                        .frame(maxWidth: 640, alignment: .leading)
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .onChange(of: model.page) { _, page in
                    if page == .settings && model.checkIsStale && !model.checking { model.runCheck() }
                }
                .sheet(isPresented: $model.whatsNewOpen) { WhatsNewSheet(model: model) }
                .sheet(isPresented: $model.suggestOpen) { SuggestSheet(model: model) }
            }
        }
        // On the window, so Change type… from a card works on any page (also during the first run).
        .sheet(item: $model.refileAsk) { _ in RefileSheet(model: model) }
    }
}

/// "What's new", over the window: once after an update, and from Settings → AI and updates.
struct WhatsNewSheet: View {
    @ObservedObject var model: MainModel
    var body: some View {
        VStack(spacing: 0) {
            ScrollView { WhatsNewView(model: model).frame(maxWidth: .infinity, alignment: .leading).padding(24) }
            Divider()
            HStack {
                Spacer()
                Button("Done") { model.whatsNewOpen = false }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 520)
        .onAppear { model.openedWhatsNew() }
        .onDisappear { model.highlightedNotes = [] }
    }
}

/// A rounded box, like the system's grouped settings.
struct Card<Content: View>: View {
    var tint: Color? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(tint?.opacity(0.12) ?? Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor).opacity(0.6)))
    }
}

/// One line of grey text that can wrap: the explanation under a title.
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
