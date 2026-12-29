import SwiftUI

struct ModeButton: View {
    let audio: Bool
    let split: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovering = false

    let style: PanelStyle
    let action: () -> Void
    private var f:Finish { Finish(scheme) }
    private var title: String { audio ? "Аудио" : "Видео" }
    private var detail: String {
        audio ? (split ? "Оригинал и две дорожки" : "Без перекодирования") : "Со звуком"
    }

    var body: some View {
        Button(action:action) {
            Group {
                switch style {
                case .studio: studioKey
                case .player: playerKey
                case .plugin: glassKey
                }
            }.contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(reduced ? nil : .easeInOut(duration:0.23),value:hovering)
        .accessibilityLabel(audio ? "Только аудио" : "Видео со звуком")
        .accessibilityHint("Проверить доступные форматы перед загрузкой")
        .help(audio ? "Лучшая доступная аудиодорожка без перекодирования" : "Видео и звук в лучшем доступном качестве")
    }

    private var studioKey: some View {
        VStack(spacing:10) {
            Signal(audio:audio,phase:hovering && !reduced ? 1 : 0).frame(width:200,height:108)
            HStack(alignment:.center) {
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.system(size:20,weight:.medium)).tracking(-0.45)
                    Text(detail)
                        .font(.system(size:12.5)).foregroundStyle(f.sub)
                }
                Spacer()
                Image(systemName:"arrow.up.right").font(.system(size:17,weight:.regular))
                    .foregroundStyle(hovering ? f.accent : f.ink)
            }
        }.frame(maxWidth:.infinity).padding(.horizontal,19).padding(.vertical,17)
        .background {
            let s=RoundedRectangle(cornerRadius:12,style:.continuous)
            s.fill(LinearGradient(colors:[f.tone(0xFCFCFC,0x333536),f.tone(0xF4F4F3,0x292B2D)],startPoint:.topLeading,endPoint:.bottomTrailing))
                .overlay(s.strokeBorder(LinearGradient(colors:[.white.opacity(f.dark ? 0.19 : 1),.black.opacity(0.13)],startPoint:.top,endPoint:.bottom),lineWidth:1))
                .shadow(color:.black.opacity(0.075),radius:3,y:2)
        }
    }

    private var playerKey: some View {
        HStack(spacing:14) {
            Image(systemName:audio ? "waveform" : "play.fill")
                .font(.system(size:audio ? 28 : 23,weight:.medium)).frame(width:32)
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.system(size:19,weight:.semibold))
                Text(detail).font(.system(size:12.5)).foregroundStyle(f.ink.opacity(0.77))
            }
        }.frame(maxWidth:.infinity).padding(.vertical,28)
        .background(f.ink.opacity(hovering ? 0.06 : 0))
    }

    private var glassKey: some View {
        VStack(spacing:12) {
            VStack(spacing:10) {
                Image(systemName:audio ? "waveform" : "play.rectangle").font(.system(size:29,weight:.medium)).frame(height:35)
                Text(audio ? "АУДИО" : "ВИДЕО").font(.system(size:12,weight:.medium)).tracking(2.5)
            }.frame(width:136,height:136)
                .background {
                    ZStack {
                        Circle().trim(from:0.05,to:0.46)
                            .stroke(Color(0x77CEFF),lineWidth:hovering ? 9 : 6).blur(radius:hovering ? 9 : 6)
                        Circle().trim(from:0.09,to:0.41)
                            .stroke(Color(0x86D4FF),lineWidth:2).padding(-2)
                        Frost(shape:Circle())
                    }.shadow(color:Color(0x0B2132).opacity(0.13),radius:9,y:6)
                }
            Text(detail).font(.system(size:12)).foregroundStyle(f.sub)
        }.frame(width:160)
    }
}

private struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.958 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(reduced ? nil : .easeOut(duration:0.14),value:configuration.isPressed)
    }
}

struct ProgressRing: View {
    let value: Double?
    var diameter: CGFloat = 92
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced

    @AppStorage("Potok.panel") var style = PanelStyle.player
    var body: some View {
        let f = Finish(scheme)
        let accent = style == .studio ? f.accent : f.tint
        let animate = value == nil && !reduced
        TimelineView(.animation(minimumInterval:1.0/30,paused:!animate)) { time in
            let turns = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1.6) / 1.6
            ZStack {
                Circle().stroke(f.line,lineWidth:3)
                Circle().trim(from:0,to:min(1,max(0,value ?? 0.26)))
                    .stroke(accent,style:StrokeStyle(lineWidth:3,lineCap:.round))
                    .rotationEffect(.degrees((animate ? turns * 360 : 0) - 90))
                    .shadow(color:accent.opacity(0.25),radius:3)
            }
        }.frame(width:diameter,height:diameter).accessibilityHidden(true)
    }
}
