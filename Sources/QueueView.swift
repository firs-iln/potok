import AppKit
import SwiftUI

struct QueueView: View {
    @ObservedObject var queue: JobQueue
    @Environment(\.colorScheme) private var scheme
    @State private var selected: Job?
    @State private var expanded = true

    private var visibleRows: Int {
        let height = NSScreen.main?.visibleFrame.height ?? 700
        return min(queue.jobs.count, max(1, min(4, Int((height - 505) / 62))))
    }

    var body: some View {
        if !queue.jobs.isEmpty {
            let f = Finish(scheme)
            Hairline()
            VStack(spacing:0) {
                HStack(spacing:10) {
                    Button { expanded.toggle() } label: {
                        HStack(spacing:8) {
                            Image(systemName:expanded ? "chevron.down" : "chevron.right")
                                .font(.system(size:10,weight:.bold)).frame(width:12)
                            Text("Очередь").font(.headline)
                            Text(queue.activeCount > 0 ? "Осталось \(queue.activeCount) из \(queue.jobs.count)" : "Завершено · \(queue.jobs.count)")
                                .foregroundStyle(f.sub).monospacedDigit()
                        }.frame(height:32).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Spacer()
                    if queue.activeCount < queue.jobs.count {
                        Button("Убрать завершённые") { queue.clearFinished() }
                            .buttonStyle(.plain).foregroundStyle(f.tint)
                            .help("Убрать из списка. Все сохранённые файлы останутся на диске.")
                    } else {
                        Text("До двух загрузок · UVR по одному треку").foregroundStyle(f.sub)
                    }
                }.font(.callout.weight(.medium)).frame(height:42)
                if expanded {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(queue.jobs.filter { $0.stage.active } + queue.jobs.reversed().filter { !$0.stage.active }) { job in
                                JobRow(job:job, show:{ selected = job }, cancel:{ queue.cancel(job) })
                            }
                        }
                    }.frame(height:CGFloat(visibleRows * 62)).padding(.bottom,13)
                }
            }.padding(.horizontal,30)
             .sheet(item:$selected) { job in
                 JobDetail(job:job,queue:queue).environment(\.colorScheme,scheme).preferredColorScheme(scheme)
             }
        }
    }
}

private extension Job {
    var status: String {
        switch stage {
        case .queued: return split ? "В очереди на загрузку · затем UVR" : "В очереди на загрузку"
        case .downloading, .separating: return message
        case .waitingUVR: return "В очереди UVR · оригинал сохранён"
        case .cancelling: return "Останавливаем…"
        case .complete: return stems.isEmpty ? "Файл сохранён" : "Три дорожки сохранены"
        case .cancelled: return saved == nil ? "Отменено" : "UVR остановлен · оригинал сохранён"
        case .failed: return saved == nil ? "Ошибка · " + warning : "Ошибка UVR · оригинал сохранён"
        }
    }

    var symbol: String {
        switch stage {
        case .queued, .waitingUVR: return "clock"
        case .downloading: return "arrow.down"
        case .separating: return "waveform"
        case .cancelling, .cancelled: return "stop.fill"
        case .complete: return "checkmark"
        case .failed: return "exclamationmark.triangle"
        }
    }
}

private struct JobRow: View {
    @ObservedObject var job: Job
    let show, cancel: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let f = Finish(scheme)
        let ink = job.stage == .failed ? f.tone(0xA7382B,0xFFAD92) : f.tint
        HStack(spacing:7) {
            Button(action:show) {
                HStack(spacing:14) {
                    ZStack {
                        if job.stage == .separating || job.stage == .downloading {
                            ProgressRing(value:job.fraction, diameter:34)
                        } else {
                            Circle().fill(ink.opacity(0.10)).frame(width:34,height:34)
                        }
                        Image(systemName:job.symbol).font(.system(size:14,weight:.semibold)).foregroundStyle(ink)
                    }.frame(width:38)
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:7) {
                            Text(job.selection.title).font(.system(size:13.5,weight:.semibold))
                            Text(job.selection.ext).font(.caption.weight(.medium)).foregroundStyle(f.sub).fixedSize()
                        }
                        Text(job.status).font(.callout).monospacedDigit()
                            .foregroundStyle(job.stage == .failed ? ink : f.sub)
                    }.lineLimit(1)
                    Spacer(minLength:0)
                    if let value = job.fraction {
                        Text(value, format:.percent.precision(.fractionLength(0)))
                            .font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(ink)
                    }
                    Image(systemName:"chevron.right").font(.caption.weight(.medium)).foregroundStyle(f.sub)
                }.frame(height:58).contentShape(Rectangle())
            }.help(job.selection.title + " · " + job.status)
            if job.saved != nil {
                Button { NSWorkspace.shared.activateFileViewerSelecting(job.files) } label: {
                    Image(systemName:"folder").frame(width:29,height:32).contentShape(Rectangle())
                }.help("Показать в Finder").accessibilityLabel("Показать в Finder")
            }
            if job.stage.active {
                let action = job.saved == nil ? "Отменить загрузку" : "Остановить UVR и оставить оригинал"
                Button(action:cancel) {
                    Image(systemName:"xmark").frame(width:29,height:32).contentShape(Rectangle())
                }.disabled(job.stage == .cancelling).help(action).accessibilityLabel(action)
            }
        }.buttonStyle(.plain).frame(height:62)
         .overlay(alignment:.top) { Hairline().padding(.leading,52) }
    }
}

private struct JobDetail: View {
    @ObservedObject var job: Job
    let queue: JobQueue
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let f = Finish(scheme)
        VStack(alignment:.leading,spacing:16) {
            Text(job.selection.title).font(.title2.bold()).lineLimit(2).textSelection(.enabled)
            Label(job.status,systemImage:job.symbol).foregroundStyle(f.tint)
                .font(.headline).fixedSize(horizontal:false,vertical:true)
            if job.stage == .failed && job.saved != nil {
                Text(job.warning).foregroundStyle(f.tone(0xA7382B,0xFFAD92)).textSelection(.enabled)
            }
            if !job.detail.isEmpty {
                Text(job.detail).lineSpacing(4).textSelection(.enabled)
            } else {
                let p = job.selection
                Text([p.ext,p.size,p.rate].joined(separator:" · ")).font(.headline)
                Text([p.video,p.audio].filter { !$0.isEmpty }.joined(separator:"\n")).lineSpacing(4)
                Text(job.folder).truncationMode(.middle).lineLimit(1).help(job.folder)
            }
            ForEach(job.files,id:\.self) { track in
                Button { NSWorkspace.shared.activateFileViewerSelecting([track]) } label: {
                    HStack(spacing:10) {
                        Image(systemName:track == job.saved ? "waveform" : track == job.stems.first ? "mic" : "pianokeys")
                            .frame(width:18)
                        Text(track.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName:"magnifyingglass").foregroundStyle(f.tint)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("Показать в Finder")
            }
            Hairline()
            HStack {
                if job.stage.active {
                    Button(job.saved == nil ? "Отменить задачу" : "Остановить UVR") { queue.cancel(job) }
                        .buttonStyle(GlassButton()).disabled(job.stage == .cancelling)
                } else if job.split && job.saved != nil && job.stems.isEmpty {
                    Button("Повторить UVR") { queue.retryUVR(job) }.buttonStyle(GlassButton())
                }
                Spacer()
                Button("Закрыть") { dismiss() }.buttonStyle(GlassButton(primary:true)).keyboardShortcut(.cancelAction)
            }
        }.foregroundStyle(f.ink).padding(25).frame(width:510).background { Backdrop() }
    }
}
