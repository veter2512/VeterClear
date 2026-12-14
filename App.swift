import SwiftUI
import AppKit

@main struct VeterClear:App {
    var body:some Scene {
        WindowGroup("VeterClear") { Panel().frame(minWidth:730,minHeight:620) }
        .commands {CommandGroup(replacing:.newItem){}}
    }
}
struct Panel:View {
    @State private var profiles:[Profile] = []
    @State private var notice = true
    @State private var busy = true
    @State private var started = false
    @State private var phase = "Ищем пользователей…"
    @State private var details = false
    @State private var finished = false
    @State private var report = ""
    var files:Int {profiles.reduce(0){$0+$1.local}}
    var web:Int {profiles.reduce(0){$0+$1.web.count}}
    var attention:Int {profiles.filter{$0.manual+$0.warnings>0}.count}
    var total:Int {files+web}
    var tone:Color {busy ? .secondary : total>0 ? .blue : attention>0 ? .orange : .teal}
    var title:String {
        if busy {return phase}
        if total>0 {return finished ? "Остались данные для очистки" : "Найдены данные Claude"}
        if attention>0 {return "Нужна дополнительная проверка"}
        return "В проверенных местах совпадений нет"
    }
    var subtitle:String {
        if busy {return "Дождитесь окончания проверки. macOS может запросить доступ."}
        if total>0 {return "Закройте браузеры, Claude и редакторы. Можно начать очистку."}
        if attention>0 {return "Автоматически удалять нечего. Проверьте отмеченные профили."}
        return "Автоматическая очистка не требуется. Проверьте Safari отдельно." 
    }
    func run(_ clean:Bool) {
        if clean {
            let a = NSAlert()
            a.alertStyle = .warning
            if !NSRunningApplication.runningApplications(withBundleIdentifier:"com.anthropic.claudefordesktop").isEmpty {
                a.messageText = "Завершите Claude Desktop через ⌘Q"
                a.runModal(); return
            }
            a.messageText = "Очистить доступные профили безвозвратно?"
            a.informativeText = profiles.filter{$0.total>0}.map{$0.name}.joined(separator:", ")+"\n\nБудут удалены найденные папки Claude целиком, история Claude Code, настройки, ключи входа, найденные cookie и хранилища указанных сайтов. Приложение в /Applications общее. Закройте браузеры во всех сеансах. Продолжайте с согласия владельцев и после резервного копирования."
            a.addButton(withTitle:"Отмена")
            a.addButton(withTitle:"Удалить и проверить").hasDestructiveAction = true
            guard a.runModal() == .alertSecondButtonReturn else {return}
        }
        let old = profiles
        notice = true
        busy = true
        phase = clean ? "Очищаем и проверяем…" : "Ищем пользователей…"
        DispatchQueue.global(qos:.userInitiated).async {
            let homes = accounts()
            var results = [Profile]()
            var lines = ["VeterClear  ·  "+Date().formatted(),clean ? "Повторная проверка":"Проверка",domains.joined(separator:", ")]
            for (index,h) in homes.enumerated() {
                let text = (clean ? "Очистка и проверка":"Проверка")+"  ·  \(index+1) из \(homes.count)"
                DispatchQueue.main.async {phase = text}
                var p = Profile(files:Scanner(profile:h))
                if clean,let prev = old.first(where:{$0.home == h}),prev.total>0 {p.clean(prev)} else {p.scan()}
                results.append(p)
                lines += ["","—— "+h+" ——","К очистке · \(p.total)   Вручную · \(p.manual)   Ограничения · \(p.warnings)","Браузеры · "+p.browsers.sorted().joined(separator:", ")]
                lines += p.files.found.map{($0.removable ? "Удалить":$0.reason)+"   "+p.files.label($0.path)}.sorted()
                lines += p.web.map{($0.key.directory ? "Хранилище":"Cookie × \($0.value)")+"   "+p.files.label($0.key.path)}.sorted()
                lines += p.issues.union(p.files.errors).sorted()+p.log
            }
            lines += ["","Safari и общие хранилища браузеров требуют отдельной проверки. Поиск по известным путям, не по всему диску. Отчёт не устанавливает историю использования."]
            let snapshot = results, output = lines.joined(separator:"\n")
            DispatchQueue.main.async {profiles = snapshot;report = output;busy = false;finished = clean;notice = true}
        }
    }
    func save() {
        let dialog = NSSavePanel()
        dialog.nameFieldStringValue = "VeterClear-\(Int(Date().timeIntervalSince1970)).txt"
        if dialog.runModal() == .OK,let url = dialog.url {
            do {try report.write(to:url,atomically:true,encoding:.utf8)}
            catch {NSAlert(error:error).runModal()}
        }
    }
    func tile(_ icon:String,_ text:String,_ number:Int)->some View {
        VStack(alignment:.leading,spacing:9) {
            Label(text,systemImage:icon).foregroundColor(.secondary)
            Text(busy ? "—":String(number)).font(.title.bold())
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Color(nsColor:.controlBackgroundColor)).cornerRadius(14)
    }
    func row(_ p:Profile)->some View {
        HStack(spacing:12) {
            Image(systemName:"person.crop.circle").font(.title).foregroundColor(.secondary)
            VStack(alignment:.leading,spacing:4) {
                Text(p.name+(p.home == NSHomeDirectory() ? "  ·  Вы":"")).bold()
                if p.accessible {
                    Text("Файлы и ключи  \(p.local)    •    Хранилища сайтов  \(p.web.count)    •    Вручную  \(p.manual)").font(.callout).foregroundColor(.secondary)
                    if p.safari>0 {Text("Safari · найдено cookie: "+String(p.safari)+" · удалите вручную").foregroundColor(.orange)}
                    if let reason = p.issues.sorted().first, p.safari == 0 {Text(reason).font(.caption).foregroundColor(.secondary)}
                    if !p.browsers.isEmpty {Text(p.browsers.sorted().joined(separator:", ")).font(.caption).foregroundColor(.secondary)}
                }
            }
            Spacer()
            Text(!p.accessible ? "Нет доступа":p.warnings>0 ? "Проверено частично":p.total>0 ? "К очистке":p.manual>0 ? "Проверить":"Не найдено")
                .font(.callout.bold()).foregroundColor(p.warnings>0 || p.manual>0 ? Color.orange : p.total>0 ? Color.blue : Color.teal)
        }.padding(.vertical,8)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(nsImage:NSApplication.shared.applicationIconImage).resizable().frame(width:44,height:44).cornerRadius(9)
                Text("VeterClear").font(.title2.bold())
                Spacer()
                Button("Подробности"){details = true}.disabled(busy)
                Button("Сохранить отчёт…",action:save).disabled(busy)
            }
            HStack(spacing:16) {
                if busy {ProgressView()} else {
                    Image(systemName:total>0 ? "folder.badge.minus":attention>0 ? "exclamationmark.circle":"checkmark.circle").font(.system(size:36)).foregroundColor(tone)
                }
                VStack(alignment:.leading,spacing:5) {
                    Text(title).font(.system(size:21,weight:.semibold))
                    Text(subtitle).foregroundColor(.secondary)
                }
            }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(tone.opacity(0.1)).cornerRadius(16)
            HStack(spacing:12) {
                tile("person.2","Профили Mac",profiles.count)
                tile("folder","Файлы и ключи",files)
                tile("globe","Хранилища сайтов",web)
            }
            Text("Пользователи").font(.headline)
            ScrollView {
                if busy {ProgressView().progressViewStyle(.linear)} else {
                    ForEach(profiles,id:\.home){p in row(p);Divider()}
                }
            }.frame(minHeight:95)
            VStack(alignment:.leading,spacing:5) {
                Label("Отдельная проверка браузеров",systemImage:"info.circle").font(.headline)
                Text("Safari → Настройки → Конфиденциальность → Управлять данными веб-сайтов. Удалите только нужные домены. Общие хранилища Chromium проверьте отдельно.")
                Text(domains.joined(separator:"   ·   ")).foregroundColor(.secondary)
            }.font(.callout).fixedSize(horizontal:false,vertical:true)
            if notice {
                HStack(spacing:12) {
                    Image(systemName:"paperplane.fill").font(.title3).foregroundColor(.white)
                        .frame(width:32,height:32).background(Color.blue).clipShape(Circle())
                    VStack(alignment:.leading,spacing:3) {
                        Text(busy ? "Помощь" : (finished ? "Повторная проверка завершена" : "Проверка завершена")).font(.caption).foregroundColor(.secondary)
                        Text("Связаться с поддержкой VeterClear").font(.headline)
                    }
                    Spacer()
                    Link("Telegram · @veter_29",destination:URL(string:"https://t.me/veter_29")!)
                        .font(.body.bold()).help("Открыть Telegram")
                    Button {notice = false} label: {Image(systemName:"xmark").foregroundColor(.secondary)}
                        .buttonStyle(.plain).accessibilityLabel("Закрыть уведомление")
                }.padding(12).background(Color.blue.opacity(0.09)).cornerRadius(12)
                .id(busy)
            }
            HStack {
                Text("Удаление без корзины").foregroundColor(.secondary)
                Spacer()
                Button("Проверить снова"){run(false)}.disabled(busy)
                Button("Очистить и проверить"){run(true)}.buttonStyle(.borderedProminent).disabled(busy || total == 0)
            }.controlSize(.large)
        }.padding(24).onAppear {if !started {started = true;run(false)}}
        .sheet(isPresented:$details){
            VStack(alignment:.leading) {
                Text("Подробности проверки").font(.title2.bold())
                ScrollView {Text(report).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
                HStack {Spacer();Button("Готово"){details = false}.keyboardShortcut(.defaultAction)}
            }.padding(22).frame(width:680,height:500)
        }
    }
}
