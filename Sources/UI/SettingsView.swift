import SwiftUI

// Ajustes (lista nativa do iOS) e Painel de controles (todos os ajustes com explicação).

struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var recorder: Recorder
    @EnvironmentObject var library: MediaLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var scheduleTime = Date().addingTimeInterval(600)
    @State private var scheduleMinutes = 0
    @State private var showDiag = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Mostrar no PC", isOn: Binding(get: { settings.p.pcMonitor }, set: { app.setPCMonitor($0) }))
                    if settings.p.pcMonitor {
                        if let addr = app.pcAddress {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Digite no navegador do PC:").font(.rounded(13)).foregroundStyle(Theme.secondary)
                                Text(addr)
                                    .font(.rounded(24, .bold))
                                    .monospacedDigit()
                                    .textSelection(.enabled)
                                    .foregroundStyle(Theme.label)
                            }
                            .padding(.vertical, 4)
                        }
                        LabeledContent("PCs conectados", value: "\(app.pcClients)")
                        if let e = app.pcError { Text(e).font(.rounded(13)).foregroundStyle(Theme.warning) }
                    }
                } header: { Text("Monitor no PC") } footer: {
                    Text("O PC e o iPhone precisam estar no mesmo roteador (PC no cabo e iPhone no Wi-Fi da mesma casa funciona). No PC, abra o Chrome e digite o endereço acima. Lá aparecem a imagem, o som, os valores e os botões de gravar e pausar. Na primeira vez, o iPhone pede permissão para usar a rede local: toque em Permitir.")
                }

                Section {
                    Picker("Codec", selection: binding(\.codec)) {
                        ForEach(CodecChoice.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Taxa de bits", selection: binding(\.bitrateMbps)) {
                        Text("Automática (\(app.effectiveBitrateAuto() / 1_000_000) Mbps)").tag(0)
                        ForEach([20, 35, 50, 80, 120, 160], id: \.self) { Text("\($0) Mbps").tag($0) }
                    }
                    Picker("Estabilização", selection: binding(\.stabilization, reconfigure: true)) {
                        ForEach(engine.format.stabilization) { Text($0.label).tag($0) }
                    }
                } header: { Text("Gravação") } footer: {
                    Text("HEVC ocupa metade do espaço do H.264 com a mesma qualidade e abre no CapCut, Premiere, DaVinci e Final Cut. Estabilização \"Cinema\" corta um pouco as bordas e deixa a imagem mais firme.")
                }
                .disabled(recorder.state != .idle)

                Section {
                    HStack {
                        Text("Próximo clipe")
                        TextField("A001_C001", text: Binding(get: { app.nextName }, set: { app.nextName = $0; app.nextNameEdited = true }))
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.characters)
                    }
                    HStack {
                        Text("Rolo")
                        TextField("A001", text: Binding(get: { settings.p.reel }, set: { settings.p.reel = String($0.prefix(8)).uppercased(); app.refreshNextName(force: true) }))
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.characters)
                    }
                    Picker("Contagem antes de gravar", selection: binding(\.countdown)) {
                        Text("Sem").tag(0)
                        Text("3 s").tag(3)
                        Text("5 s").tag(5)
                        Text("10 s").tag(10)
                    }
                } header: { Text("Clipes") }

                Section {
                    DatePicker("Começar às", selection: $scheduleTime, displayedComponents: .hourAndMinute)
                    Stepper(scheduleMinutes == 0 ? "Até eu parar" : "Por \(scheduleMinutes) min", value: $scheduleMinutes, in: 0...120, step: 1)
                    if let d = app.scheduledAt {
                        Text("Programada para \(d.formatted(date: .omitted, time: .shortened))").foregroundStyle(Theme.ok)
                        Button("Cancelar programação", role: .destructive) { app.cancelSchedule() }
                    } else {
                        Button("Programar") { app.schedule(at: scheduleTime, minutes: scheduleMinutes) }
                    }
                } header: { Text("Gravação programada") } footer: {
                    Text("Funciona com o app aberto e o iPhone desbloqueado; o app mantém a tela acesa até a hora.")
                }

                Section {
                    Picker("Modo", selection: binding(\.uiMode)) {
                        Text("Completo").tag(UIModeChoice.full)
                        Text("Painel de controles").tag(UIModeChoice.panel)
                    }
                    Toggle("Explicações curtas nos controles", isOn: binding(\.hints))
                    Toggle("Espelhar a câmera frontal no monitor", isOn: binding(\.mirrorFront))
                    Toggle("Obturador em graus", isOn: binding(\.shutterAsAngle))
                } header: { Text("Tela") } footer: {
                    Text("Os dois modos são manuais. No modo Painel, tocar em ISO, obturador, foco ou balanço abre a lista com todos os ajustes e o que cada um faz.")
                }

                Section {
                    LabeledContent("Clipes neste iPhone", value: "\(library.clips.count) · \(bytesText(library.totalBytes()))")
                    LabeledContent("Livre no iPhone", value: bytesText(app.freeBytes))
                    LabeledContent("Tempo de gravação", value: "≈ \(app.minutesLeft) min")
                } header: { Text("Armazenamento") } footer: {
                    Text("Os clipes ficam no app Arquivos em No meu iPhone > Cinema Camera > Clipes. Apagar o app apaga os clipes: salve os importantes na Fotos ou no computador.")
                }

                Section {
                    Button(app.lastCrash != nil ? "Ver diagnóstico e o motivo da última falha" : "Ver o que este iPhone libera") { showDiag = true }
                } header: { Text("Diagnóstico") } footer: {
                    if app.lastCrash != nil { Text("O app fechou sozinho da última vez. Abra, toque em Copiar e mande o texto para correção.") }
                }

                Section {
                    Text("Cinema Camera 1.0").foregroundStyle(Theme.secondary)
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
            .sheet(isPresented: $showDiag) { DiagnosticsView(text: diagnosticsText()).preferredColorScheme(.dark) }
        }
    }

    private func diagnosticsText() -> String {
        var t = ""
        if let c = app.lastCrash { t = "ÚLTIMA VEZ QUE O APP FECHOU SOZINHO\n\n" + c + "\n\n--------\n\n" }
        return t + engine.diagnostics()
    }

    private func binding<T>(_ kp: WritableKeyPath<Prefs, T>, reconfigure: Bool = false) -> Binding<T> {
        Binding(get: { settings.p[keyPath: kp] }, set: { v in
            settings.p[keyPath: kp] = v
            if reconfigure { engine.reconfigure(prefs: settings.p) { note in if let note { app.show(note, .warn) } } }
        })
    }
}

struct DiagnosticsView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.label)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Diagnóstico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Copiar") { UIPasteboard.general.string = text } }
            }
        }
    }
}

struct PanelView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var engine: CameraEngine
    private let groups: [(String, [ControlID])] = [
        ("Exposição", [.iso, .shutter, .ev]),
        ("Foco", [.focus, .zoom]),
        ("Cor", [.wb, .look]),
        ("Monitor", [.peaking, .zebra, .histogram, .guides, .grid, .more]),
        ("Som", [.audio]),
        ("Formato", [.format]),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(groups, id: \.0) { group in
                        VStack(alignment: .leading, spacing: 14) {
                            Text(group.0).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                            ForEach(group.1) { id in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(id.title).font(.rounded(19, .semibold))
                                    Text(id.explain).font(.rounded(14)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                                    ControlContent(id: id)
                                }
                                .padding(16)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Painel de controles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
        }
    }
}
