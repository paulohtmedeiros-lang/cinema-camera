import SwiftUI

// Visual do app: preto e cinzas do próprio iPhone, fonte arredondada do sistema,
// branco para leitura, azul para seleção, vermelho só para gravação.
enum Theme {
    static let background = Color.black
    static let surface = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let surface2 = Color(red: 44 / 255, green: 44 / 255, blue: 46 / 255)
    static let surface3 = Color(red: 58 / 255, green: 58 / 255, blue: 60 / 255)
    static let label = Color.white
    static let secondary = Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)
    static let tertiary = Color(red: 99 / 255, green: 99 / 255, blue: 102 / 255)
    static let accent = Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255)
    static let record = Color(red: 255 / 255, green: 69 / 255, blue: 58 / 255)
    static let warning = Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255)
    static let ok = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// Botão simples de fundo cinza, cantos arredondados (sem pílula, sem vidro).
struct PlainButtonStyleCC: ButtonStyle {
    var selected = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(compact ? 13 : 15, .medium))
            .foregroundStyle(selected ? Color.black : Theme.label)
            .padding(.horizontal, compact ? 10 : 14)
            .frame(minHeight: compact ? 32 : 40)
            .background(selected ? Theme.label : Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Hint: View {
    let text: String
    var warning = false
    var body: some View {
        Text(text)
            .font(.rounded(13))
            .foregroundStyle(warning ? Theme.warning : Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
