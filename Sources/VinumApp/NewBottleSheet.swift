import SwiftUI
import VinumCore

struct NewBottleSheet: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New bottle")
                .font(.headline)

            Form {
                TextField("Name", text: $model.newBottleName)
                Picker("Backend", selection: $model.newBottleBackend) {
                    ForEach(Bottle.Backend.allCases, id: \.self) { option in
                        Text(option.displayName).tag(option)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    model.showingNewBottle = false
                }
                .keyboardShortcut(.cancelAction)
                Button("Create") {
                    model.submitNewBottle()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.newBottleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
