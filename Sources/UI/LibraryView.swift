import SwiftUI
import AVKit

// Biblioteca de clipes, no jeito de uma câmera de cinema: nome de rolo e clipe,
// formato e duração à vista, ficha completa ao abrir.

struct LibraryView: View {
    @EnvironmentObject var library: MediaLibrary
    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if library.clips.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nenhum clipe ainda.").font(.rounded(17, .semibold))
                        Text("Os vídeos ficam guardados neste iPhone assim que você para de gravar. Também aparecem no app Arquivos, em No meu iPhone > Cinema Camera > Clipes.")
                            .font(.rounded(14)).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                } else {
                    Text("\(library.clips.count) \(library.clips.count == 1 ? "clipe" : "clipes") · \(bytesText(library.totalBytes()))")
                        .font(.rounded(13)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(library.clips) { clip in
                            NavigationLink(value: clip) { ClipCard(clip: clip) }.buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .background(Theme.background)
            .navigationTitle("Clipes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } }
            }
            .navigationDestination(for: ClipMeta.self) { clip in ClipDetail(clipID: clip.id) }
        }
    }
}

struct ClipCard: View {
    let clip: ClipMeta
    @EnvironmentObject var library: MediaLibrary
    @State private var thumb: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Rectangle().fill(Theme.surface)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        if let thumb { Image(uiImage: thumb).resizable().scaledToFill() }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(durationText(clip.duration))
                    .font(.rounded(11, .semibold)).monospacedDigit()
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 5))
                    .padding(6)
            }
            .overlay(alignment: .topLeading) {
                if clip.recovered { tag("Recuperado", Theme.warning) } else if clip.exported { tag("Exportado", Theme.label) }
            }
            Text(clip.name).font(.rounded(14, .semibold)).lineLimit(1)
            Text("\(clip.width)×\(clip.height) · \(clip.fps) qps · \(clip.codec)")
                .font(.rounded(11)).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .task { thumb = await library.thumbnail(clip) }
    }

    private func tag(_ t: String, _ c: Color) -> some View {
        Text(t).font(.rounded(10, .bold)).foregroundStyle(.black)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(c, in: RoundedRectangle(cornerRadius: 5))
            .padding(6)
    }
}

struct ClipDetail: View {
    let clipID: String
    @EnvironmentObject var library: MediaLibrary
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false
    @State private var exporting = false

    private var clip: ClipMeta? { library.clips.first { $0.id == clipID } }

    var body: some View {
        ScrollView {
            if let clip {
                VStack(alignment: .leading, spacing: 14) {
                    VideoPlayer(player: player)
                        .aspectRatio(CGFloat(max(clip.width, 1)) / CGFloat(max(clip.height, 1)), contentMode: .fit)
                        .frame(maxHeight: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if clip.recovered {
                        Hint(text: "Este clipe foi recuperado de uma gravação interrompida. O último segundo pode ter ficado de fora.", warning: true)
                    }
                    if clip.dropped > 0 {
                        Hint(text: "\(clip.dropped) quadros foram perdidos durante a gravação (aparelho ocupado ou quente). Para evitar, use HEVC, menos quadros por segundo ou feche outros apps.", warning: true)
                    }
                    VStack(spacing: 8) {
                        InfoRow(label: "Resolução", value: "\(clip.width)×\(clip.height)")
                        InfoRow(label: "Quadros por segundo", value: "\(clip.fps)")
                        InfoRow(label: "Duração", value: durationText(clip.duration))
                        InfoRow(label: "Formato", value: "MOV · \(clip.codec) · \(clip.bitrate / 1_000_000) Mbps")
                        InfoRow(label: "Tamanho", value: bytesText(clip.bytes))
                        InfoRow(label: "Áudio", value: clip.audio)
                        InfoRow(label: "Lente", value: clip.lens)
                        InfoRow(label: "Imagem", value: clip.look.map { "look gravado: \($0)" } ?? "original da câmera")
                        InfoRow(label: "Ajustes", value: clip.settings)
                        InfoRow(label: "Gravado em", value: clip.createdAt.formatted(date: .abbreviated, time: .shortened))
                    }
                    .padding(14)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ShareLink(item: library.url(for: clip)) { actionLabel("square.and.arrow.up", "Compartilhar") }
                        Button { library.saveToPhotos(clip) { app.show($0, $0.hasPrefix("Salvo") ? .ok : .warn) } } label: { actionLabel("photo.on.rectangle", "Salvar na Fotos") }
                        Button { exporting = true } label: { actionLabel("crop", "Exportar recorte ou look") }
                        Button { newName = clip.name; renaming = true } label: { actionLabel("pencil", "Renomear") }
                        Button(role: .destructive) { confirmDelete = true } label: { actionLabel("trash", "Excluir", color: Theme.record) }
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
        }
        .background(Theme.background)
        .navigationTitle(clip?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let c = clip { player = AVPlayer(url: library.url(for: c)) } }
        .onDisappear { player?.pause() }
        .alert("Renomear clipe", isPresented: $renaming) {
            TextField("Nome", text: $newName)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar") {
                if let c = clip, let renamed = library.rename(c, to: newName) {
                    player = AVPlayer(url: library.url(for: renamed))
                } else {
                    app.show("Não foi possível renomear.", .warn)
                }
            }
        }
        .confirmationDialog("Excluir este clipe?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir do iPhone", role: .destructive) {
                if let c = clip {
                    player?.pause()
                    library.delete(c)
                    app.refreshNextName()
                    dismiss()
                }
            }
        } message: {
            Text("O arquivo será apagado deste iPhone e não dá para desfazer. Se quiser guardar, compartilhe ou salve na Fotos antes.")
        }
        .sheet(isPresented: $exporting) {
            if let c = clip { ExportView(clip: c).environmentObject(library).environmentObject(app).preferredColorScheme(.dark) }
        }
    }

    private func actionLabel(_ icon: String, _ text: String, color: Color = Theme.label) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
            Text(text).font(.rounded(14, .medium)).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ExportView: View {
    let clip: ClipMeta
    @EnvironmentObject var library: MediaLibrary
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var guideID = "2.39"
    @State private var lookID = "neutro"
    @State private var mix = 1.0
    @State private var custom = 2.0
    @State private var progress: Double?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Recorte", selection: $guideID) {
                        ForEach(Guides.all) { g in Text(g.ratio == 0 ? "Sem recorte" : "\(g.label) · \(g.detail)").tag(g.id) }
                    }
                    if guideID == "custom" {
                        Slider(value: $custom, in: 0.5...3, step: 0.01) { Text("Proporção") }
                        Text(String(format: "%.2f:1", custom).replacingOccurrences(of: ".", with: ",")).foregroundStyle(Theme.secondary)
                    }
                } footer: { Text("Corta as bordas para a proporção escolhida, centralizado.") }
                Section {
                    Picker("Look", selection: $lookID) {
                        ForEach(Looks.presets) { p in Text(p.name).tag(p.id) }
                        ForEach(app.customLUTs) { f in Text("\(f.name) (LUT)").tag(f.id) }
                    }
                    if lookID != "neutro" {
                        Slider(value: $mix, in: 0...1) { Text("Intensidade") }
                    }
                } footer: { Text("O look fica gravado na imagem do arquivo novo. O original não muda.") }
                Section {
                    if let progress {
                        ProgressView(value: progress)
                        Text("Exportando... \(Int(progress * 100))%").foregroundStyle(Theme.secondary)
                    } else {
                        Button("Exportar") { run() }
                    }
                }
            }
            .navigationTitle("Exportar \(clip.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
    }

    private func run() {
        var p = settingsCopy()
        p.lookID = lookID
        let lut = app.currentLUT(p)
        let ratio = Guides.ratio(guideID, custom: custom)
        let name = lookID == "neutro" ? nil : app.lookName(p)
        progress = 0
        library.export(clip, ratio: ratio, look: lut, lookName: name, mix: mix, progress: { progress = $0 }) { result in
            progress = nil
            switch result {
            case .success(let c):
                app.show("Exportado: \(c.name)", .ok)
                dismiss()
            case .failure(let e):
                app.show("A exportação falhou: \(e.localizedDescription)", .error)
            }
        }
    }

    private func settingsCopy() -> Prefs { app.settings.p }
}
