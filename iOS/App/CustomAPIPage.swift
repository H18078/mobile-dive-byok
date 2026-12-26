import SwiftUI

/// Settings for any OpenAI-compatible server the owner brings a key for (BYOK).
/// Speech recognition stays on this iPhone; only text and the shared screen
/// pictures reach the server.
struct CustomAPIPage: View {
    let save: (CustomAPI) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var saved = CustomAPI.read()
    @State private var address = ""
    @State private var model = ""
    @State private var key = ""
    @State private var pixels = true
    @State private var extra = ""
    @State private var models = [String]()
    @State private var message: String?
    @State private var busy = false
    @State private var task: Task<Void, Never>?

    private var endpoint: URL? { CustomAPI.endpoint(address) }
    private var reuse: Bool { saved?.key(for: endpoint) != nil && key.isEmpty }

    var body: some View {
        FlightPage(title: "Your API", id: "custom.done", close: { dismiss() }) {
            FlightTitle(title: "Use your own API", words: "Any server that speaks the OpenAI chat completions API: your own key, your own model.")
            FlightSection(title: "OpenAI-compatible server", footer: "Use a server this iPhone can reach. Localhost means this phone. The API key is saved in Keychain.") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Base URL").font(.subheadline.bold())
                    TextField("https://api.example.com/v1", text: $address)
                        .keyboardType(.URL).accessibilityIdentifier("custom.url")
                    Divider()
                    Text("API key").font(.subheadline.bold())
                    SecureField(reuse ? "Using saved key" : "Optional for a keyless server", text: $key)
                        .accessibilityIdentifier("custom.key")
                }.padding(18)
            }
            if endpoint?.scheme?.lowercased() == "http" {
                Text("HTTP is unencrypted. Anyone able to watch this network could read your key, screen and requests or change commands. Use HTTPS whenever possible.")
                    .font(.footnote.bold()).foregroundStyle(FlightPalette.stop).padding(.horizontal, 16)
            }
            FlightSection(title: "Model", footer: "Choose a model that supports images, streaming and tool calls. Loading the list sends only your key to the server.") {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("Model ID", text: $model).padding(18).accessibilityIdentifier("custom.model")
                    if !models.isEmpty {
                        Divider().padding(.leading, 18)
                        Picker("Available models", selection: $model) {
                            if !models.contains(model) { Text("Choose a model").tag(model) }
                            ForEach(models, id: \.self) { Text($0).tag($0) }
                        }.padding(.horizontal, 18).padding(.vertical, 8)
                    }
                    Divider().padding(.leading, 18)
                    Toggle("Counts in pixels", isOn: $pixels).padding(.horizontal, 18).padding(.vertical, 8)
                    Divider().padding(.leading, 18)
                    Button("Load models") { submit(list: true) }.buttonStyle(FlightTextButton()).padding(.horizontal, 12).padding(.vertical, 2)
                }
            }
            FlightSection(title: "Extra request JSON", footer: "Optional JSON added to every request. For example, DeepSeek’s thinking mode is on by default; turn it off with {\"thinking\":{\"type\":\"disabled\"}}.") {
                TextField("{}", text: $extra, axis: .vertical).lineLimit(1...4)
                    .font(.callout.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(.asciiCapable).padding(.horizontal, 18).padding(.vertical, 14)
                    .accessibilityIdentifier("custom.extra")
            }
            Text("During calls, your server and its provider receive screenshots and transcribed requests. Speech recognition runs on this iPhone. Saving may download Apple’s speech model for your language.")
                .font(.footnote).foregroundStyle(FlightPalette.detail).padding(.horizontal, 18).fixedSize(horizontal: false, vertical: true)
        } bottom: {
            VStack(spacing: 6) {
                if let message { Text(message).font(.footnote).multilineTextAlignment(.center).accessibilityIdentifier("custom.trouble") }
                Button(busy ? "Please wait…" : "Save and use this API") { submit(list: false) }
                    .buttonStyle(FlightButton()).accessibilityIdentifier("custom.save")
            }.frame(maxWidth: 480).frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 6)
        }
        .disabled(busy)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .onAppear {
            address = saved?.base.absoluteString ?? ""
            model = saved?.model ?? ""
            pixels = saved?.pixels ?? true
            extra = saved?.extra ?? ""
        }
        .onChange(of: address) { _, _ in models = []; message = nil }
        .onChange(of: key) { _, _ in models = []; message = nil }
        .onDisappear { task?.cancel() }
    }

    private func submit(list: Bool) {
        guard let endpoint else {
            message = "Enter an HTTPS URL or a local HTTP address without credentials, query or fragment."
            return
        }
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard list || !id.isEmpty else { message = "Enter a model ID."; return }
        let token = key.isEmpty ? saved?.key(for: endpoint) ?? "" : key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.utf8.allSatisfy({ (33...126).contains($0) }) else { message = "Check the API key for spaces or line breaks."; return }
        busy = true
        message = nil
        task = Task {
            defer { busy = false }
            if list {
                do { models = try await CustomAPI.models(base: endpoint, key: token) }
                catch { message = (error as? CustomAPIError)?.message ?? "Couldn’t load models. Check the URL or enter the ID manually." }
                if models.isEmpty, message == nil { message = "No models returned. Enter an ID manually." }
            } else {
                let more = extra.trimmingCharacters(in: .whitespacesAndNewlines)
                let config = CustomAPI(base: endpoint, model: id, key: token, pixels: pixels, extra: more.isEmpty ? nil : more)
                if save(config) {
                    Task.detached { await LocalEars.prepare() }
                    dismiss()
                } else { message = "Finish any call and unlock your phone to save." }
            }
        }
    }
}
