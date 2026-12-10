import SwiftUI

/// First-launch sheet explaining the macOS permissions a file manager needs.
/// Nothing is requested until the user presses a button.
struct PermissionsOnboardingView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(systemName: "lock.shield")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Choose What Win Finder Can Access")
                    .font(.headline)
                Text("macOS protects some of your folders. You decide which ones Win Finder may open, and you can change this at any time in Settings ▸ Permissions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding([.top, .horizontal], 20)

            Form {
                PermissionsSections()
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(String(localized: "Continue")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .primaryActionButtonStyle()
            }
            .padding([.bottom, .horizontal], 20)
        }
        .frame(width: 520)
    }
}
