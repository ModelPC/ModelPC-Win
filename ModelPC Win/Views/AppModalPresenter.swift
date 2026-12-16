import SwiftUI
import AppKit

/// İki pencere (Ana Pencere ve Masaüstü) açıkken sayfaların, uyarıların ve onay kutularının
/// yalnızca etkin pencere üzerinde açılmasını sağlar; aynı sayfa iki pencerede birden açılmaz.
struct AppModalPresenter: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let window: AppWindowTarget

    private var sheetBinding: Binding<ActiveSheet?> {
        Binding(
            get: { model.activeWindow == window ? model.sheet : nil },
            set: { newValue in
                if newValue == nil {
                    if model.activeWindow == window { model.sheet = nil }
                } else {
                    model.activeWindow = window
                    model.sheet = newValue
                }
            }
        )
    }

    private var alertBinding: Binding<AlertItem?> {
        Binding(
            get: { model.activeWindow == window ? model.alert : nil },
            set: { newValue in
                if newValue == nil && model.activeWindow == window { model.alert = nil }
            }
        )
    }

    private var installerChoiceBinding: Binding<Bool> {
        Binding(
            get: { model.activeWindow == window && model.installerChoice != nil },
            set: { presented in
                if !presented && model.activeWindow == window { model.installerChoice = nil }
            }
        )
    }

    private var removalBinding: Binding<Bool> {
        Binding(
            get: { model.activeWindow == window && model.removalCandidate != nil },
            set: { presented in
                if !presented && model.activeWindow == window { model.removalCandidate = nil }
            }
        )
    }

    func body(content: Content) -> some View {
        content
            .background(WindowFocusObserver(target: window))
            .sheet(item: sheetBinding) { sheet in
                Group {
                    switch sheet {
                    case .settings(let id):
                        if let program = model.program(id) {
                            ProgramSettingsView(program: program)
                        }
                    case .log(let id):
                        LogView(programID: id)
                    case .install(let session):
                        InstallFlowView(session: session)
                    case .store:
                        StoreView()
                    case .directX12(let steamID):
                        DirectX12View(programID: steamID)
                    }
                }
                .environmentObject(model)
            }
            .alert(item: alertBinding) { item in
                if item.offersDirectX12 {
                    return Alert(title: Text(item.title), message: Text(item.message),
                                 primaryButton: .default(Text("DirectX 12 Desteği Ekle…")) {
                                     model.activeWindow = window
                                     model.sheet = .directX12(item.programID)
                                 },
                                 secondaryButton: .cancel(Text("Tamam")))
                }
                if item.offersLog, let id = item.programID {
                    return Alert(title: Text(item.title), message: Text(item.message),
                                 primaryButton: .default(Text("Günlüğü Göster")) {
                                     model.activeWindow = window
                                     model.sheet = .log(id)
                                 },
                                 secondaryButton: .cancel(Text("Tamam")))
                }
                return Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("Tamam")))
            }
            .confirmationDialog(
                "Bu bir kurulum dosyasına benziyor",
                isPresented: installerChoiceBinding,
                presenting: model.installerChoice
            ) { url in
                Button("Kur ve kurulan programı ekle") {
                    model.activeWindow = window
                    model.startInstall(url)
                }
                Button("Doğrudan listeye ekle") { model.addProgram(url) }
                Button("Vazgeç", role: .cancel) {}
            } message: { url in
                Text("“\(url.lastPathComponent)” bir kurulum programı olabilir. Kurulursa, kurulum bittiğinde kurulan program otomatik olarak bulunup listeye eklenir.")
            }
            .confirmationDialog(
                "Program kaldırılsın mı?",
                isPresented: removalBinding,
                presenting: model.removalCandidate
            ) { program in
                Button("Kaldır ve Verilerini Sil", role: .destructive) { model.remove(program.id) }
                Button("Vazgeç", role: .cancel) {}
            } message: { program in
                Text(removalMessage(for: program))
            }
    }

    private func removalMessage(for program: WinProgram) -> String {
        let others = model.programsSharingEnvironment(with: program)
        if others.isEmpty {
            return "“\(program.name)” listeden kaldırılacak ve programın Windows alanı (kurulu dosyalar, ayarlar, kayıtlar) tamamen silinecek. Mac'teki orijinal .exe dosyanız silinmez."
        }
        return "“\(program.name)” listeden kaldırılacak. Aynı kurulumdan gelen \(others.map(\.name).joined(separator: ", ")) bu alanı kullanmaya devam ettiği için Windows alanı, onlar da kaldırıldığında silinecek."
    }
}

/// Bir SwiftUI penceresi odak (key window) aldığında `AppModel.activeWindow` değerini günceller.
private struct WindowFocusObserver: NSViewRepresentable {
    let target: AppWindowTarget

    func makeCoordinator() -> Coordinator { Coordinator(target: target) }

    func makeNSView(context: Context) -> NSView {
        let view = ObserverView()
        view.onAttach = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.target = target
    }

    final class ObserverView: NSView {
        var onAttach: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onAttach?(window)
        }
    }

    final class Coordinator: NSObject {
        var target: AppWindowTarget
        private var observer: NSObjectProtocol?

        init(target: AppWindowTarget) { self.target = target }

        func attach(to window: NSWindow?) {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
                self.observer = nil
            }
            guard let window else { return }
            if window.isKeyWindow {
                Task { @MainActor in AppModel.shared.activeWindow = self.target }
            }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in AppModel.shared.activeWindow = self.target }
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}
