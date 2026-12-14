import Foundation
import Darwin

struct Item: Hashable {
    let path:String
    let reason:String
    var removable:Bool { reason.isEmpty }
}
struct Scanner {
    let home:String
    let system:String
    let live:Bool
    let fm = FileManager.default
    var found = Set<Item>()
    var errors = Set<String>()
    init(test:String? = nil, profile:String? = nil) {
        live = test == nil
        system = test ?? ""
        home = profile ?? test.map{$0+"/home"} ?? NSHomeDirectory()
    }
    func label(_ p:String)->String {
        p.hasPrefix(home+"/") ? "~"+String(p.dropFirst(home.count)) : p
    }
    // Never descend through a symlink in a parent component.
    func check(_ p:String) throws -> mode_t? {
        var path = ""
        for part in p.split(separator:"/") {
            path += "/"+part
            var info = stat()
            if lstat(path,&info) != 0 {
                if errno == ENOENT { return nil }
                throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))
            }
            let kind = info.st_mode & S_IFMT
            if path == p { return kind }
            if kind != S_IFDIR { throw NSError(domain:NSPOSIXErrorDomain,code:Int(ENOTDIR)) }
        }
        return nil
    }
    mutating func add(_ p:String,_ reason:String = "") {
        do {
            guard let kind = try check(p) else { return }
            var why = reason
            if p.hasSuffix("/Claude.app") && (kind != S_IFDIR || Bundle(path:p)?.bundleIdentifier != "com.anthropic.claudefordesktop") { why = "Не подтверждён идентификатор приложения" }
            if p.hasSuffix("/bin/claude") {
                let target = try? fm.destinationOfSymbolicLink(atPath:p)
                if target?.contains("/share/claude/versions/") != true && target?.contains("@anthropic-ai/claude-code/") != true {why = "Проверьте установку вручную"}
            }
            found.insert(Item(path:p,reason:why))
        } catch { errors.insert(label(p)+" — "+error.localizedDescription) }
    }
    mutating func names(_ dir:String)->[String] {
        do {
            guard let kind = try check(dir) else {return []}
            guard kind == S_IFDIR else { errors.insert(label(dir)+" — ссылка или не каталог"); return [] }
            return try fm.contentsOfDirectory(atPath:dir)
        } catch {errors.insert(label(dir)+" — "+error.localizedDescription); return []}
    }
    func key(_ service:String,delete:Bool = false) throws -> Int32 {
        let task = Process()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/security")
        task.arguments = [delete ? "delete-generic-password":"find-generic-password","-s",service]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        return task.terminationStatus
    }
    mutating func scan() {
        found.removeAll()
        errors.removeAll()
        let id = "com.anthropic.claudefordesktop"
        for relative in [".claude",".claude.json",".cache/claude",".cache/claude-cli",".config/claude",".local/share/claude",".local/state/claude",".local/bin/claude","Applications/Claude.app","Library/Application Support/Claude","Library/Logs/Claude","Library/Caches/Claude","Library/Caches/claude-cli","Library/Preferences/"+id+".plist","Library/Saved Application State/"+id+".savedState","Library/HTTPStorages/"+id+".binarycookies","Library/Cookies/"+id+".binarycookies","Library/Caches/"+id+".ShipIt"] {
            add(home+"/"+relative)
        }
        for d in ["Caches","Logs","HTTPStorages","WebKit","Application Support","Application Scripts","Containers"] {add(home+"/Library/"+d+"/"+id)}
        for name in names(home) where name == ".claude.json.backup" || name.hasPrefix(".claude.json.backup.") {add(home+"/"+name)}
        for editor in [".vscode",".vscode-insiders",".cursor",".windsurf"] {
            let d = home+"/"+editor+"/extensions"
            for name in names(d) where name.hasPrefix("anthropic.claude-code-") {add(d+"/"+name)}
        }
        for editor in ["Code","Cursor","Code - Insiders","Windsurf"] {
            add(home+"/Library/Application Support/"+editor+"/User/globalStorage/anthropic.claude-code")
        }
        if !live || home == NSHomeDirectory() {
        add(system+"/Applications/Claude.app")
        let manual = "Общая установка или политика"
        for p in ["/Library/Application Support/ClaudeCode","/Library/Managed Preferences/com.anthropic.claudecode.plist","/opt/homebrew/Caskroom/claude","/opt/homebrew/Caskroom/claude-code","/usr/local/Caskroom/claude","/usr/local/Caskroom/claude-code","/opt/homebrew/bin/claude","/usr/local/bin/claude","/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code","/usr/local/lib/node_modules/@anthropic-ai/claude-code"] {add(system+p,manual)}
        }
        for prefix in [".npm-global",".local"] + names(home+"/.nvm/versions/node").map({".nvm/versions/node/"+$0}) {
            add(home+"/"+prefix+"/lib/node_modules/@anthropic-ai/claude-code")
            add(home+"/"+prefix+"/bin/claude")
        }
        let jb = home+"/Library/Application Support/JetBrains"
        for ide in names(jb) {
            let dir = jb+"/"+ide+"/plugins"
            for n in names(dir) where n.lowercased().contains("claude") {add(dir+"/"+n,"Плагин IDE")}
        }
        if live && home == NSHomeDirectory() {
            for s in ["Claude Code-credentials","Claude Safe Storage"] {
                do {
                    let code = try key(s)
                    if code == 0 {found.insert(Item(path:"Keychain/"+s,reason:""))}
                    else if code != 44 {errors.insert("Keychain/"+s+" — код "+String(code))}
                } catch {errors.insert(s+" — "+error.localizedDescription)}
            }
            if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"],dir != home+"/.claude" { errors.insert("Задан CLAUDE_CONFIG_DIR. Проверьте отдельно.") }
        }
        // Only inspect names. Avoid walking libraries, dependency trees and mounted volumes.
        let skip:Set<String> = [".git","node_modules",".Trash",".cache",".npm",".nvm",".local","Library","Applications","Pictures","Music","Movies","vendor",".venv"]
        var stack = [home], count = 0
        while let dir = stack.popLast() {
            for n in names(dir) {
                count += 1
                if count > 180000 {errors.insert("Достигнут предел поиска по проектам");return}
                let p = dir+"/"+n
                if dir == home && n == ".claude" {continue}
                if [".claude",".claude.json","claude.md","claude.local.md",".mcp.json","claude_desktop_config.json","claude.app"].contains(n.lowercased()) {
                    if dir != home || n != ".claude.json" {add(p,"Возможные данные проекта")}
                    continue
                }
                if skip.contains(n) || n.hasSuffix(".app") || n.hasSuffix(".photoslibrary") {continue}
                var st = stat()
                if lstat(p,&st) != 0 {if errno != ENOENT {errors.insert(label(p)+" — нет доступа")};continue}
                if st.st_mode & S_IFMT == S_IFDIR {stack.append(p)}
            }
        }
    }
    mutating func clean(_ approved:Set<Item>)->[String] {
        scan()
        var log = [String]()
        for i in approved.intersection(found).filter({$0.removable}).sorted(by:{$0.path<$1.path}) {
            do {
                if i.path.hasPrefix("Keychain/") {
                    let code = try key(String(i.path.dropFirst(9)),delete:true)
                    if code != 0 {log.append("Ошибка Keychain \(code) — "+i.path);continue}
                } else {
                    guard try check(i.path) != nil else {continue}
                    try fm.removeItem(atPath:i.path)
                }
                log.append("Удалено   "+label(i.path))
            } catch { log.append("Ошибка   "+label(i.path)+" — "+error.localizedDescription) }
        }
        let before = errors
        scan()
        errors.formUnion(before)
        return log
    }
}
