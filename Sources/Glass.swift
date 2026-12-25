import SwiftUI

extension Color {
    init(_ rgb: Int) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255,
                  green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

enum PanelStyle: Int, CaseIterable {
    case studio = 1, player, plugin
    var name: String {
        switch self {
        case .studio: return "01   Студия"
        case .player: return "02   Плеер"
        case .plugin: return "03   Плагин"
        }
    }
}

struct Finish {
    let dark: Bool
    init(_ scheme: ColorScheme) { dark = scheme == .dark }
    func tone(_ day:Int,_ night:Int)->Color { Color(dark ? night : day) }
    var ink: Color {tone(0x1B1B1B,0xF5F5F3)}
    var paper: Color {tone(0xEDECE9,0x222325)}
    var accent: Color {tone(0xF34917,0xFF5C26)}
    var sub: Color {tone(0x515154,0xC0C1C3)}

    var tint: Color {tone(0x235C82,0xA6D9FB)}
    var line: Color {ink.opacity(0.13)}
}

struct Backdrop: View {
    var home = false
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) var opaque
    @AppStorage("Potok.panel") var style = PanelStyle.player

    var body: some View {
        let f = Finish(scheme)
        ZStack {
            f.paper
            if !opaque {
                switch style {
                case .studio: EmptyView()
                case .player: playerLight(f)
                case .plugin:
                    LinearGradient(colors:[f.tone(0xF5F7FA,0x33373D),f.tone(0xD1D8DF,0x191C20)],
                                   startPoint:.top,endPoint:.bottom)
                }
            }
        }.clipped().allowsHitTesting(false)
    }

    private func playerLight(_ f:Finish) -> some View {
        ZStack {
            f.tone(0xF2EFEC,0x222225)
            ForEach(0..<5) {i in
                Ellipse().fill(f.tone([0xE6C9AF,0xA29CAF,0xD67850,0xD8EEFA,0xF4E7DB][i],
                                       [0xAC734B,0x474564,0xB33F1D,0x456082,0x19191E][i]))
                    .frame(width:470,height:174).rotationEffect(.degrees(-31))
                    .offset(x:CGFloat([210,25,120,-176,212][i]),y:CGFloat([-82,88,0,-40,164][i]))
            }
        }.blur(radius:42).opacity(home ? 0.80 : 0.25)
    }
}

struct Frost<S:InsettableShape>: View {
    let shape:S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let f = Finish(scheme)
        let strong = opaque || contrast == .increased
        ZStack {
            if strong {
                shape.fill(f.tone(0xFBFBFA,0x28282A))
                shape.strokeBorder(f.ink.opacity(0.36),lineWidth:1)
            } else {
                shape.fill(.ultraThinMaterial).opacity(0.24)
                shape.fill(LinearGradient(colors:[f.tone(0xFFFFFF,0x424044).opacity(0.72),f.tone(0xFFFFFF,0x272529).opacity(0.4)],
                                          startPoint:.topLeading,endPoint:.bottomTrailing))
                shape.strokeBorder(LinearGradient(colors:[.white.opacity(f.dark ? 0.38 : 0.92),.clear,.white.opacity(0.52)],
                                                   startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1.3)
            }
        }.shadow(color:.black.opacity(0.08),radius:10,y:4).allowsHitTesting(false)
    }
}
struct Hairline: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Finish(scheme).line.frame(height:0.7).accessibilityHidden(true)
    }
}


struct ThemeControl: View {
    @Binding var dark: Bool
    var body: some View {
        let name = dark ? "Включить светлую тему" : "Включить тёмную тему"
        Button { dark.toggle() } label: {
            Image(systemName:dark ? "sun.max" : "moon").font(.system(size:16,weight:.medium))
                .frame(width:35,height:35).contentShape(Rectangle())
        }.buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

struct GlassButton: ButtonStyle {
    var primary = false
    @Environment(\.colorScheme) private var scheme
    @AppStorage("Potok.panel") var style = PanelStyle.player
    func makeBody(configuration:Configuration) -> some View {
        let f = Finish(scheme)
        let shape=RoundedRectangle(cornerRadius:style == .studio ? 9 : 19,style:.continuous)
        return configuration.label
            .font(.system(size:13.5,weight:.semibold))
            .foregroundStyle(primary ? f.paper : f.ink)
            .padding(.horizontal,18).frame(height:37)
            .background {
                if primary { shape.fill(f.ink) }
                else { Frost(shape:shape) }
            }
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(shape)
    }
}

struct UVRSwitch: View {
    @Binding var enabled: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var available
    @AppStorage("Potok.panel") var style = PanelStyle.player
    var body: some View {
        let f = Finish(scheme)
        Button { enabled.toggle() } label: {
            Group {
                switch style {
                case .studio:
                    HStack(spacing:9) {
                        Text("UVR").font(.system(size:12,weight:.medium,design:.monospaced))
                        Capsule().fill(enabled ? f.accent : f.sub.opacity(0.55)).frame(width:30,height:18)
                            .overlay(alignment:enabled ? .trailing : .leading) {
                                Circle().fill(.white).frame(width:14,height:14).padding(.horizontal,2)
                            }
                    }.frame(height:26)
                case .player:
                    HStack(spacing:6) {
                        Image(systemName:enabled ? "checkmark.circle.fill" : "circle")
                        Text("UVR").fontWeight(.semibold)
                    }.padding(.horizontal,13).padding(.vertical,8).background { Frost(shape:Capsule()) }
                case .plugin:
                    HStack(spacing:6) {
                        Circle().fill(enabled ? f.tone(0x2685B3,0xA6DCFD) : f.sub.opacity(0.4))
                            .frame(width:6,height:6).shadow(color:enabled ? Color(0x6CBFFD) : .clear,radius:4)
                        Text("UVR").font(.system(size:11,weight:.semibold)).tracking(0.6)
                    }.frame(width:66,height:29).background { Frost(shape:Capsule()) }
                }
            }.foregroundStyle(enabled ? f.ink : f.sub).contentShape(Rectangle()).opacity(available ? 1 : 0.5)
        }.buttonStyle(.plain)
            .help("Разделить вокал и инструментал при загрузке аудио")
            .accessibilityLabel("Разделить вокал и инструментал")
            .accessibilityValue(enabled ? "Включено" : "Выключено")
    }
}
