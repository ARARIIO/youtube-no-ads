import SwiftUI
import WebKit

@MainActor
@Observable
final class PlayerModel {
    var statusText = FilterStatusText.updating
    var canGoBack = false
    var webView: WKWebView?
    private var didStart = false
    private let coordinator = YouTubeWebCoordinator()

    func start() async {
        guard !didStart else {
            return
        }
        didStart = true
        coordinator.onCanGoBack = { [weak self] value in
            self?.canGoBack = value
        }
        let page = await FilterPipeline.prepare()
        statusText = FilterStatusText.line(notice: page.notice, date: page.listDate)
        webView = YouTubeWebFactory.make(
            ruleList: page.ruleList,
            userScriptSource: page.userScript,
            coordinator: coordinator
        )
    }

    func goBack() {
        guard webView?.canGoBack == true else {
            return
        }
        webView?.goBack()
    }

    func reload() {
        webView?.reload()
    }
}

struct PlayerScreen: View {
    @State private var model = PlayerModel()

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let webView = model.webView {
                    YouTubeWebView(webView: webView)
                } else {
                    Color.black
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 2) {
                iconButton(
                    systemImage: "chevron.backward",
                    label: "Назад",
                    isEnabled: model.canGoBack
                ) {
                    model.goBack()
                }

                iconButton(
                    systemImage: "arrow.clockwise",
                    label: "Перезагрузка",
                    isEnabled: model.webView != nil
                ) {
                    model.reload()
                }

                Spacer(minLength: 8)

                Text(model.statusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("filterStatus")
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .padding(.vertical, 2)
            .background(.bar)
        }
        .background(Color.black)
        .task {
            await model.start()
        }
    }

    private func iconButton(
        systemImage: String,
        label: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 36, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}
