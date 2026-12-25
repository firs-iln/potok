import SwiftUI

extension MainView {
    var themeControl: some View {
        ThemeControl(dark:Binding(get:{scheme == .dark}, set:{theme = $0 ? "dark" : "light"}))
    }

    func mode(_ audio:Bool) -> some View {
        ModeButton(audio:audio,split:model.splitVocals,style:style) {
            model.inspect(audio:audio)
        }
    }

    @ViewBuilder var home: some View {
        switch style {
        case .studio: studio
        case .player: player
        case .plugin: plugin
        }
        if model.setup == .fetching || model.setup.failed {
            componentStatus.padding(.bottom,14)
        }
        if !model.browser.isEmpty {
            Text("Для проверки и загрузки будут использованы cookies из " + browser + ".")
                .font(.callout).foregroundStyle(f.sub).padding(.bottom,13)
        }
    }

    var componentStatus:some View {
        Button { model.showComponents = true } label: {
            HStack(spacing:7) {
                Image(systemName:model.setup.failed ? "exclamationmark.triangle" : "waveform")
                switch model.setup {
                case .fetching: Text("Загружаем Inst HQ 3 · \(Int(model.installProgress * 100)) %")
                case .broken: Text("Проверить установку «Потока»")
                case .unavailable: Text("UVR недоступен · Проверить модель")
                default: Text("Проверяем компоненты…")
                }
                Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold))
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).font(.callout.weight(.medium)).foregroundStyle(f.tint)
    }

    @ViewBuilder var problem: some View {
        if !model.error.isEmpty {
            notice(model.error,warning:true).padding(.top,12)
        }
    }

    var brand: some View {
        HStack(spacing:7) {
            HStack(spacing:2) {
                ForEach(0..<4) { i in
                    Rectangle().fill(f.accent).frame(width:4,height:19)
                         .offset(y:CGFloat(i%2==0 ? 1 : -2))
                }
            }.transformEffect(CGAffineTransform(a:1,b:0,c:-0.22,d:1,tx:2,ty:0))
            Text("Поток").font(.custom("HelveticaNeue-Bold",size:25)).tracking(-1.2)
        }
    }
    var studio: some View {
        VStack(spacing:0) {
            HStack {
                brand
                Spacer()
                themeControl.padding(.trailing,-8)
            }.padding(.bottom,16)
            linkInput
            problem
            HStack(spacing:12) {
                mode(false)
                mode(true)
            }.padding(.top,12)
            HStack(spacing:20) {
                browserMenu
                folder
                Spacer()
                UVRSwitch(enabled:$model.splitVocals)
            }.font(.system(size:12.5,weight:.medium)).foregroundStyle(f.sub).padding(.top,17)
        }.padding(.horizontal,26).padding(.bottom,17).padding(.top,10)
    }

    var player: some View {
        VStack(spacing:0) {
            HStack {
                Text("Поток").font(.system(size:29,weight:.bold)).tracking(-1.0)
                Spacer()
                themeControl.background { Frost(shape:Circle()) }
            }
            linkInput.padding(.top,20)
            problem
            let shape = RoundedRectangle(cornerRadius:29,style:.continuous)
            HStack(spacing:0) {
                mode(false)
                f.ink.opacity(0.14).frame(width:1,height:49)
                mode(true)
            }.clipShape(shape).background { Frost(shape:shape) }.padding(.top,16)
            HStack(spacing:16) {
                browserMenu.frame(maxWidth:.infinity,alignment:.leading)
                UVRSwitch(enabled:$model.splitVocals).fixedSize()
                folder.frame(maxWidth:.infinity,alignment:.trailing)
            }.padding(.horizontal,8).padding(.top,24).font(.system(size:13,weight:.medium))
        }.padding(.horizontal,30).padding(.bottom,27).padding(.top,16)
    }

    var plugin: some View {
        VStack(spacing:0) {
            VStack(spacing:0) {
                ZStack {
                    HStack {
                        Spacer()
                        themeControl.padding(.trailing,-8)
                    }.foregroundStyle(Color(0xD0D6DF))
                    VStack(spacing:0) {
                        ZStack {
                            Circle().trim(from:0.62,to:0.88)
                                .stroke(LinearGradient(colors:[.white.opacity(0.1),Color(0xA5DEFF),.white.opacity(0.1)],startPoint:.leading,endPoint:.trailing),lineWidth:1.15)
                                .frame(width:308,height:308).offset(y:150)
                                .shadow(color:Color(0x77D0FF),radius:4)
                            Circle().fill(.white).frame(width:4,height:4).offset(y:-4)
                                .shadow(color:Color(0x76CEFF),radius:4)
                        }.frame(height:25)
                        Text("ПОТОК").font(.system(size:17,weight:.medium)).tracking(6).padding(.leading,6).foregroundStyle(Color(0xE3F2FD))
                    }
                }
                linkInput.padding(.top,22).padding(.bottom,23)
            }.padding(.top,9).padding(.horizontal,30)
             .background {
                 RadialGradient(colors:[Color(0x283947),Color(0x12161B)],center:.top,startRadius:20,endRadius:265)
                     .padding(.top,-32)
             }
            problem.padding(.horizontal,30)
            HStack(spacing:32) {
                mode(false)
                UVRSwitch(enabled:$model.splitVocals)
                mode(true)
            }.padding(.vertical,24)
            HStack {
                browserMenu
                Spacer()
                folder
            }
                .font(.system(size:13,weight:.medium)).foregroundStyle(f.sub)
                .padding(.horizontal,32).padding(.vertical,14)
                .overlay(alignment:.top) { Hairline() }
        }
    }
}
