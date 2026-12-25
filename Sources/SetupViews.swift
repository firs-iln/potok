import AppKit
import SwiftUI

struct Browser:Identifiable {
    let id, title, bundle:String
    var app:URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle) }

    static let all = [
        Browser(id:"chrome", title:"Chrome", bundle:"com.google.Chrome"),
        Browser(id:"safari", title:"Safari", bundle:"com.apple.Safari"),
        Browser(id:"firefox", title:"Firefox", bundle:"org.mozilla.firefox"),
        Browser(id:"brave", title:"Brave", bundle:"com.brave.Browser"),
        Browser(id:"edge", title:"Edge", bundle:"com.microsoft.edgemac"),
        Browser(id:"opera", title:"Opera", bundle:"com.operasoftware.Opera"),
        Browser(id:"vivaldi", title:"Vivaldi", bundle:"com.vivaldi.Vivaldi"),
        Browser(id:"chromium", title:"Chromium", bundle:"org.chromium.Chromium"),
        Browser(id:"whale", title:"Whale", bundle:"com.naver.Whale")
    ]
}

struct LoginView:View {
    @ObservedObject var model:Session
    let prompt:LoginPrompt
    @Environment(\.colorScheme) var scheme
    @State private var choices:[Browser] = []
    @State private var selection = ""
    @State private var waiting = false
    @State private var problem = ""
    @State private var attempt = UUID()
    private var selected:Browser? { choices.first { $0.id == selection } }
    private var f:Finish { Finish(scheme) }

    func refresh() {
        choices = Browser.all.filter { $0.app != nil }
        selection = choices.first { $0.id == model.preferredBrowser }?.id ?? choices.first?.id ?? ""
    }

    func resetWait() {
        attempt = UUID()
        problem = ""
        waiting = false
    }

    func openSite() {
        guard let url = model.loginOrigin, let app = selected?.app else { refresh(); return }
        resetWait()
        waiting = true
        let token = attempt
        NSWorkspace.shared.open([url],withApplicationAt:app,configuration:.init()) { _, error in
            if error != nil {
                DispatchQueue.main.async {
                    guard attempt == token else { return }
                    waiting = false
                    problem = "Не удалось открыть браузер. Откройте сайт вручную или смените браузер."
                }
            }
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:11) {
                Image(systemName:"person.crop.circle").foregroundStyle(f.tint).font(.system(size:25))
                Text(waiting ? "Ожидаем входа" : "Вход через браузер").font(.title2.bold())
            }
            if prompt.audio == nil {
                Text("Для открытых записей вход обычно не нужен. Если сайт просит войти, выберите браузер с вашим аккаунтом.")
                TextField("Ссылка на запись · https://",text:$model.link)
                    .textFieldStyle(.plain).padding(.horizontal,14).frame(height:38)
                    .background { Frost(shape:RoundedRectangle(cornerRadius:16)) }
            } else {
                Text(prompt.reason)
            }
            if choices.isEmpty {
                Text("Не нашли поддерживаемый браузер. Подойдут Chrome, Firefox, Safari, Brave, Edge, Opera, Vivaldi, Chromium или Whale.")
                Button("Обновить список") { refresh() }
            } else {
                VStack(alignment:.leading,spacing:11) {
                    HStack {
                        Picker("Браузер",selection:$selection) {
                            ForEach(choices) { b in Text(b.title).tag(b.id) }
                        }.frame(width:210)
                        Spacer()
                        if model.loginOrigin != nil {
                            Button { openSite() } label: {
                                Label(waiting ? "Открыть снова" : "Открыть сайт",systemImage:"arrow.up.right.square")
                                    .foregroundStyle(f.tint).fontWeight(.semibold)
                            }.buttonStyle(.plain)
                        }
                    }
                    if let origin = model.loginOrigin, let host = origin.host {
                        HStack(spacing:7) {
                            Image(systemName:"lock")
                            Text(verbatim:host).fontWeight(.semibold).lineLimit(2).truncationMode(.middle)
                        }
                        if waiting {
                            Text("Войдите на сайте в \(selected?.title ?? "браузере"), вернитесь сюда и подтвердите вход.")
                        } else {
                            Text("Если вы уже вошли, продолжайте сразу. При нескольких профилях откройте нужный последним.")
                        }
                    } else {
                        Text("Вставьте ссылку HTTPS, чтобы выбрать сайт для входа.")
                    }
                    if !problem.isEmpty { Text(problem) }
                }.padding(16).background { Frost(shape:RoundedRectangle(cornerRadius:18,style:.continuous)) }
                Text("При проверке ссылки yt-dlp получит доступ к cookies всего профиля. macOS может запросить доступ к Связке ключей. Из данных входа сохранится только название браузера. Для следующей ссылки понадобится новое разрешение.")
                    .font(.callout).foregroundStyle(f.sub)
            }
            HStack(spacing:12) {
                Button("Отмена") { model.login = nil }.keyboardShortcut(.cancelAction).buttonStyle(GlassButton())
                if !model.browser.isEmpty {
                    Button("Без входа") { model.forgetBrowser() }.buttonStyle(.plain)
                }
                Spacer()
                let enabled = model.loginOrigin != nil && selected != nil
                Button(prompt.audio == nil ? (waiting ? "Я вошёл" : "Разрешить для ссылки") :
                        (waiting ? "Я вошёл · проверить" : "Проверить доступ")) { model.useBrowser(selection) }
                    .buttonStyle(GlassButton(primary:true)).disabled(!enabled).opacity(enabled ? 1 : 0.4)
            }
        }.font(.system(size:13.5)).lineSpacing(2).fixedSize(horizontal:false, vertical:true)
            .padding(24).frame(width:480).foregroundStyle(f.ink).background { Backdrop() }
            .onAppear { refresh() }
            .onChange(of:selection) { _,_ in resetWait() }
            .onChange(of:model.link) { _,_ in resetWait() }
    }
}

struct ComponentsView:View {
    @ObservedObject var model:Session
    @Environment(\.colorScheme) var scheme
    @Environment(\.dismiss) var dismiss
    var body:some View {
        let f = Finish(scheme)
        VStack(alignment:.leading,spacing:18) {
            Text("Компоненты").font(.title2.bold())
            VStack(alignment:.leading,spacing:12) {
                ForEach(Array(zip(["yt-dlp","FFmpeg","Deno"],model.versions)),id:\.0) { name,version in
                    HStack {
                        Image(systemName:"checkmark.circle").foregroundStyle(f.tint)
                        Text(name)
                        Spacer()
                        Text(version).monospacedDigit().foregroundStyle(f.sub)
                    }
                }
                if !model.versions.isEmpty { Hairline() }
                if model.setup.busy {
                    Text(model.setup == .fetching ? "Загрузка модели Inst HQ 3 · 66,8 МБ" : "Проверяем компоненты…")
                    if model.setup == .fetching { ProgressView(value:model.installProgress) }
                } else {
                    Label(model.componentMessage,systemImage:model.setup.failed ? "exclamationmark.triangle" : "checkmark.circle")
                }
            }.font(.system(size:13.5,weight:.medium)).padding(16).frame(maxWidth:.infinity,alignment:.leading)
                .background { Frost(shape:RoundedRectangle(cornerRadius:18,style:.continuous)) }
            if model.setup != .broken {
                Text("Модель UVR нужна только для разделения дорожек. Обработка идёт на этом Mac.").foregroundStyle(f.sub)
            }
            HStack {
                Button("Проверить заново") { model.prepare() }.buttonStyle(GlassButton())
                    .disabled(model.setup.busy).opacity(model.setup.busy ? 0.5 : 1)
                Spacer()
                Button("Готово") { dismiss() }.buttonStyle(GlassButton(primary:true)).keyboardShortcut(.cancelAction)
            }
        }.fixedSize(horizontal:false,vertical:true).padding(24).frame(width:410)
            .foregroundStyle(f.ink).background { Backdrop() }
    }
}
