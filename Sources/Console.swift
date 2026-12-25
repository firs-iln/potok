import AppKit
import SwiftUI

struct MainView: View {
    @ObservedObject var model: Session
    @Environment(\.colorScheme) var osAppearance
    @AppStorage("Potok.theme") var theme = ""
    @AppStorage("Potok.panel") var style = PanelStyle.player
    @State private var showFormats = false
    @FocusState private var urlFocus: Bool
    var manualScheme: ColorScheme? {
        switch theme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
    var scheme: ColorScheme { manualScheme ?? osAppearance }
    var f: Finish { Finish(scheme) }
    var browser: String { Browser.all.first { $0.id == model.browser }?.title ?? "Вход через браузер" }

    var body: some View {
        VStack(spacing:0) {
            if model.phase != .home { header }
            VStack(spacing:0) {
                switch model.phase {
                case .home: home
                case .reading, .saving: activity
                case .review: if let item = model.preview { review(item) }
                case .done: if let url = model.saved { finished(url) }
                }
            }.frame(maxWidth:.infinity)
        }
        .frame(width:600)
        .fixedSize(horizontal:false, vertical:true)
        .background { Backdrop(home:model.phase == .home && model.error.isEmpty).padding(.top,-32) }
        .foregroundStyle(f.ink)
        .tint(f.tint)
        .sheet(isPresented:$showFormats) {
            if let p = model.preview {
                FormatsView(item:p).environment(\.colorScheme,scheme).preferredColorScheme(scheme)
            }
        }
        .environment(\.colorScheme,scheme)
        .preferredColorScheme(manualScheme)
        .sheet(item:$model.login) { prompt in
            LoginView(model:model,prompt:prompt).environment(\.colorScheme,scheme).preferredColorScheme(scheme)
        }
        .sheet(isPresented:$model.showComponents) {
            ComponentsView(model:model).environment(\.colorScheme,scheme).preferredColorScheme(scheme)
        }
        .onAppear { urlFocus = true; model.start() }
        .onChange(of:model.phase) { _, step in if step == .home { urlFocus = true } }
        .onChange(of:style) { _,_ in if model.phase == .home { urlFocus = true } }

    }

    var header: some View {
        VStack(spacing:0) {
            ZStack {
                centerMark
            }.frame(maxWidth:.infinity,minHeight:36)
                .overlay(alignment:.topTrailing) {
                    themeControl
                        .background { if style == .player { Frost(shape:Circle()) } }
                        .padding(.trailing,30)
                }
            switch model.phase {
            case .home: EmptyView()
            case .review:
                if let p = model.preview {
                    glassTitle(p.title, subtitle:p.subtitle)
                }
            case .reading: glassTitle("Проверяем доступные форматы",subtitle:nil)
            case .saving: glassTitle(model.preview?.title ?? "Загрузка",subtitle:nil)
            case .done:
                if let url = model.saved {
                    let s = model.stems.isEmpty && model.warning.isEmpty ? url : url.deletingLastPathComponent()
                    glassTitle(model.stems.isEmpty ? (model.warning.isEmpty ? "Файл сохранён" : "Оригинал сохранён") : "Три дорожки сохранены",
                               subtitle:s.lastPathComponent)
                }
            }
        }
        .padding(.top,10)
        .frame(maxWidth:.infinity)
    }

    @ViewBuilder var centerMark: some View {
        switch model.phase {
        case .home: EmptyView()
        case .review:
            Label(model.audioOnly ? "Аудио" : "Видео",systemImage:model.audioOnly ? "waveform" : "play.fill")
                .font(.system(size:15,weight:.semibold))
                .foregroundStyle(style == .studio ? f.ink : f.tint)
        case .reading, .saving:
            ZStack {
                ProgressRing(value:model.fraction)
                if let value = model.fraction {
                    Text(value,format:.percent.precision(.fractionLength(0)))
                        .font(.system(size:20,weight:.medium,design:.rounded)).monospacedDigit()
                        .accessibilityLabel("Прогресс")
                        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
                } else {
                    Image(systemName:model.separating ? "waveform" : "arrow.down.to.line")
                        .font(.system(size:24,weight:.medium)).foregroundStyle(f.tint)
                }
            }.padding(.top,22).padding(.bottom,10)
        case .done:
            Image(systemName:model.warning.isEmpty ? "checkmark" : "exclamationmark.triangle")
                .font(.system(size:25,weight:.semibold))
                .foregroundStyle(model.warning.isEmpty ? f.tint : f.tone(0x9E5300,0xFFCB8C))
                .frame(width:58,height:58).background { Frost(shape:Circle()) }
                .padding(.bottom,7)
        }
    }

    func glassTitle(_ name:String, subtitle:String?) -> some View {
        VStack(spacing:5) {
            Text(name).font(.system(size:19,weight:.semibold)).foregroundStyle(f.ink)
                .lineLimit(2).help(name).textSelection(.enabled)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle).lineLimit(1).truncationMode(.middle).help(subtitle)
                    .font(.system(size:13,weight:.medium)).foregroundStyle(f.sub)
            }
        }.multilineTextAlignment(.center).padding(.horizontal,32).padding(.top,8).padding(.bottom,10)
    }

    var linkInput: some View {
        let field = Finish(style == .plugin ? .dark : scheme)
        let outline = RoundedRectangle(cornerRadius:style == .player ? 24 : 10,style:.continuous)
        return HStack(spacing:12) {
            Image(systemName:"link").font(.system(size:16,weight:.medium))
                .foregroundStyle(field.sub)
            ZStack(alignment:.leading) {
                if model.link.isEmpty {
                    Text("Ссылка на видео или аудио").foregroundStyle(field.sub)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                TextField("", text:$model.link)
                    .accessibilityLabel("Ссылка на видео или аудио")
                    .focused($urlFocus).textFieldStyle(.plain)
                    .tint(field.tint)
                    .onSubmit { model.inspect(audio:false) }
            }.font(.system(size:15))
            if !model.link.isEmpty {
                Button {
                    model.link = ""
                    urlFocus = true
                } label: {
                    Image(systemName:"xmark.circle.fill").foregroundStyle(field.sub)
                }.buttonStyle(.plain).help("Очистить ссылку").accessibilityLabel("Очистить ссылку")
            }
            Button {
                if let text = NSPasteboard.general.string(forType:.string) { model.link = text }
                urlFocus = true
            } label: {
                HStack(spacing:8) {
                    Text("Вставить").font(.system(size:13.5,weight:.medium))
                    if style == .studio { Image(systemName:"arrow.down.doc") }
                }.frame(height:32).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.horizontal,style == .player ? 19 : 16).frame(height:style == .plugin ? 46 : 48)
        .foregroundStyle(field.ink)
        .background {
            switch style {
            case .plugin:
                outline.fill(.white.opacity(0.065)).overlay(outline.strokeBorder(.white.opacity(0.14)))
            case .studio:
                outline.fill(f.tone(0xFBFBFA,0x111213)).overlay(outline.strokeBorder(f.ink.opacity(0.10)))
            case .player:
                Frost(shape:outline)
            }
        }
        .overlay(outline.strokeBorder(field.ink.opacity(urlFocus ? 0.18 : 0),lineWidth:1).allowsHitTesting(false))
        .environment(\.colorScheme,style == .plugin ? .dark : scheme)
    }

    var browserMenu:some View {
        Button { model.login = LoginPrompt() } label: {
            HStack(spacing:7) {
                Image(systemName:model.browser.isEmpty ? "person.crop.circle" : "person.crop.circle.fill")
                    .foregroundStyle(model.browser.isEmpty ? f.sub : f.tint).font(.system(size:16))
                Text(browser).lineLimit(1)
                Image(systemName:"chevron.right").font(.system(size:10,weight:.semibold)).foregroundStyle(f.sub)
            }.padding(.vertical,6).contentShape(Rectangle())
        }.buttonStyle(.plain).fixedSize()
            .help("Выбрать браузер, если сайт требует входа").accessibilityLabel(model.browser.isEmpty ? browser : "Вход · " + browser)
    }

    var folder: some View {
        Button { model.chooseFolder() } label: {
            HStack(spacing:8) {
                Image(systemName:"folder").font(.system(size:15)).foregroundStyle(f.sub)
                Text(model.folderURL.lastPathComponent.isEmpty ? "/" : FileManager.default.displayName(atPath:model.folder))
                    .font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold)).foregroundStyle(f.sub)
            }.padding(.vertical,6).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .help("Изменить папку сохранения · " + model.folder)
            .accessibilityLabel("Папка сохранения · " + model.folderURL.lastPathComponent)
    }

    func notice(_ text:String,warning:Bool = false) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:8) {
            Image(systemName:warning ? "exclamationmark.triangle" : "info.circle")
            Text(text).fixedSize(horizontal:false,vertical:true)
        }.font(.system(size:12.5,weight:.medium))
            .foregroundStyle(warning ? f.tone(0xA7382B,0xFFAD92) : f.sub)
            .frame(maxWidth:.infinity,alignment:.leading)
    }

    @ViewBuilder func review(_ p: Preview) -> some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:0) {
                metric("Формат",p.ext)
                f.line.frame(width:1,height:35)
                metric(p.size.hasPrefix("≈") ? "Оценка размера" : "Размер файла",p.size)
                f.line.frame(width:1,height:35)
                metric(model.audioOnly ? "Битрейт аудио" : "Общий битрейт",p.rate)
            }.padding(.vertical,16)
                .background { Frost(shape:RoundedRectangle(cornerRadius:20,style:.continuous)) }
            VStack(alignment:.leading,spacing:8) {
                if !p.video.isEmpty { spec("play.rectangle",p.video) }
                spec("waveform",p.audio)
                HStack {
                    Text("ID  " + p.ids).font(.system(size:12,weight:.medium,design:.monospaced))
                        .lineLimit(1).foregroundStyle(f.sub)
                    Spacer()
                    Button { showFormats = true } label: {
                        HStack(spacing:5) {
                            Text("Все форматы (\(p.formats.count))")
                            Image(systemName:"chevron.right").font(.system(size:10,weight:.bold))
                        }.foregroundStyle(f.tint).font(.system(size:13,weight:.semibold))
                    }.buttonStyle(.plain)
                }
            }
            if model.audioOnly {
                Hairline()
                splitOption(p)
            }
            if !p.notes.isEmpty {
                let notes = VStack(alignment:.leading,spacing:6) {
                    ForEach(p.notes, id:\.self) { s in notice(s) }
                }
                ViewThatFits(in:.vertical) {
                    notes.fixedSize(horizontal:false,vertical:true)
                    ScrollView { notes }
                }.frame(maxHeight:78)
            }
        }.padding(.horizontal,30).padding(.vertical,19)
        Hairline()
        HStack(spacing:14) {
            Button("Назад") { model.stop() }.buttonStyle(GlassButton()).keyboardShortcut(.cancelAction)
            folder
            Spacer(minLength:0)
            Button { model.confirm() } label: {
                Label(model.willSeparate ? "Скачать и разделить" : "Скачать",systemImage:"arrow.down.to.line")
                    .fixedSize()
            }.buttonStyle(GlassButton(primary:true)).keyboardShortcut(.defaultAction)
                .disabled(!model.canConfirm).opacity(model.canConfirm ? 1 : 0.42)
        }.padding(.horizontal,28).frame(height:71)
    }

    func metric(_ label:String,_ value:String) -> some View {
        VStack(spacing:5) {
            Text(label).font(.system(size:12,weight:.medium)).foregroundStyle(f.sub)
            Text(value).font(.system(size:20,weight:.semibold,design:.rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
        }.padding(.horizontal,6).frame(maxWidth:.infinity)
    }

    func spec(_ symbol:String,_ s:String) -> some View {
        HStack(alignment:.firstTextBaseline, spacing:10) {
            Image(systemName:symbol).foregroundStyle(f.sub).frame(width:18)
            Text(s).font(.system(size:13.5,weight:.medium)).fixedSize(horizontal:false,vertical:true)
        }
    }

    func splitOption(_ p: Preview) -> some View {
        HStack(spacing:18) {
            UVRSwitch(enabled:Binding(get:{model.willSeparate},set:{model.splitVocals = $0}))

            VStack(alignment:.leading,spacing:4) {
                Text("Разделить вокал и инструментал").font(.headline)
                if model.setup != .ready {
                    componentStatus
                    if model.willSeparate { Text("Для загрузки только оригинала выключите UVR.").foregroundStyle(f.sub) }
                } else if model.willSeparate {
                    Text("Оригинал в \(p.ext) и две дорожки WAV в одной папке")
                    Text("Inst HQ 3 · 44,1 кГц · 32-bit float · ещё \(p.extraSize)").foregroundStyle(f.sub)
                } else {
                    Text("Сохранить оригинал и два WAV с помощью UVR").foregroundStyle(f.sub)
                }
            }.font(.callout).fixedSize(horizontal:false,vertical:true)
        }
    }

    var activity: some View {
        VStack(spacing:20) {
            Text(model.phase == .reading ? "Получаем сведения об источнике…" : model.message)
                .font(.system(size:15,weight:.medium)).monospacedDigit()
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            if model.separating {
                Label("Оригинал сохранён. Разделение идёт на этом Mac.",systemImage:"checkmark.circle")
                    .foregroundStyle(f.sub)
            }
            Button(model.separating ? "Остановить" : "Отменить") { model.cancel() }
                .buttonStyle(GlassButton()).keyboardShortcut(.cancelAction)
        }.padding(.horizontal,30).frame(minHeight:197)
    }

    @ViewBuilder func finished(_ url: URL) -> some View {
        VStack(alignment:.leading,spacing:15) {
            if !model.stems.isEmpty {
                ForEach([url] + model.stems,id:\.self) { track in
                    Button { NSWorkspace.shared.activateFileViewerSelecting([track]) } label: {
                        HStack(spacing:12) {
                            Image(systemName: track == url ? "waveform" :
                                    (track == model.stems.first ? "mic" : "pianokeys"))
                                .foregroundStyle(f.sub).frame(width:18)
                            Text(track.lastPathComponent).font(.system(size:14,weight:.medium))
                            Spacer()
                            Image(systemName:"magnifyingglass").foregroundStyle(f.tint)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Показать в Finder")
                }
                Hairline()
            }
            if !model.warning.isEmpty { notice(model.warning,warning:true) }
            Text(model.message).font(.system(size:13.5,weight:.medium)).foregroundStyle(f.sub)
                .lineSpacing(5).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
        }.padding(.vertical,23).padding(.horizontal,30).frame(maxWidth:.infinity,alignment:.leading)
        Hairline()
        HStack {
            Button("Новая ссылка") { model.stop(clear:true) }.buttonStyle(GlassButton()).keyboardShortcut(.cancelAction)
            Spacer()
            Button { NSWorkspace.shared.activateFileViewerSelecting([url] + model.stems) } label: {
                Label("Показать в Finder",systemImage:"folder")
            }.buttonStyle(GlassButton(primary:true)).keyboardShortcut(.defaultAction)
                .disabled(!model.canConfirm).opacity(model.canConfirm ? 1 : 0.42)
        }.padding(.horizontal,28).frame(height:71)
    }
}

struct FormatsView: View {
    let item:Preview
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let f = Finish(scheme)
        VStack(spacing:0) {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text("Доступные форматы").font(.title2.bold())
                    Text("Галочкой отмечен выбор. Знак ≈ означает оценку размера.")
                        .font(.callout).foregroundStyle(f.sub)
                }
                Spacer()
                Button("Готово") { dismiss() }.buttonStyle(GlassButton(primary:true)).keyboardShortcut(.cancelAction)
            }.padding(21)
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(Array(item.formats.enumerated()),id:\.offset) { _, row in
                        HStack(spacing:12) {
                            Image(systemName:"checkmark.circle.fill").foregroundStyle(f.tint).opacity(row.chosen ? 1 : 0)
                            VStack(alignment:.leading,spacing:5) {
                                Text("\(row.kind)   ·   \(row.ext)   ·   ID \(row.id)").font(.headline)
                                Text(row.details).font(.callout).foregroundStyle(f.sub).fixedSize(horizontal:false,vertical:true)
                            }
                            Spacer(minLength:0)
                            VStack(alignment:.trailing,spacing:4) {
                                Text(row.size)
                                Text(row.rate).font(.callout).foregroundStyle(f.sub)
                            }.monospacedDigit().fixedSize()
                        }.padding(.vertical,14).padding(.horizontal,20)
                            .background(row.chosen ? f.tint.opacity(0.09) : .clear)
                        Hairline()
                    }
                }
            }
        }.frame(width:570,height:min(455, max(170, 88 + CGFloat(item.formats.count) * 70)))
            .foregroundStyle(f.ink).background { Backdrop() }
    }
}
