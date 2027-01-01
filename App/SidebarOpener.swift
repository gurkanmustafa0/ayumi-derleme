import SwiftUI


struct SidebarAction {
    let show: () -> Void
}

private struct SidebarActionKey: EnvironmentKey {
    static let defaultValue: SidebarAction? = nil
}

extension EnvironmentValues {

    var sidebarAction: SidebarAction? {
        get { self[SidebarActionKey.self] }
        set { self[SidebarActionKey.self] = newValue }
    }
}





private struct SidebarOpener: ViewModifier {
    @Environment(\.sidebarAction) private var action

    func body(content: Content) -> some View {
        content.overlay(alignment: .topLeading) {
            if let action {
                GeometryReader { geo in

                    if geo.frame(in: .global).minX < 1 {
                        Button { action.show() } label: {
                            Image(systemName: "sidebar.left")
                                .font(.system(size: 19))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Kenar Çubuğunu Göster")
                        .accessibilityIdentifier("sidebar-open")
                        .padding(.leading, 4)
                    }
                }
            }
        }
    }
}

extension View {

    func sidebarOpener() -> some View { modifier(SidebarOpener()) }
}
