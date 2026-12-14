import Foundation
import SQLite3
import AppKit

let domains = ["claude.ai","claude.com","anthropic.com","claudeusercontent.com"]
func matchesSite(_ input:String)->Bool {
    var host = input.lowercased()
    if host.first == "." {host.removeFirst()}
    if host.last == "." {host.removeLast()}
    return domains.contains{host == $0 || host.hasSuffix("."+$0)}
}
enum WebError:Error {case unavailable}
func cookies(_ path:String, firefox:Bool, remove:Bool) throws -> Int {
    let table = firefox ? "moz_cookies":"cookies", column = firefox ? "host":"host_key"
    var db:OpaquePointer?
    defer {sqlite3_close(db)}
    let flags = (remove ? SQLITE_OPEN_READWRITE:SQLITE_OPEN_READONLY) | SQLITE_OPEN_NOFOLLOW
    guard sqlite3_open_v2(path,&db,flags,nil) == SQLITE_OK else {throw WebError.unavailable}
    func exec(_ sql:String) throws {
        guard sqlite3_exec(db,sql,nil,nil,nil) == SQLITE_OK else {throw WebError.unavailable}
    }
    try exec("PRAGMA trusted_schema=OFF; BEGIN "+(remove ? "IMMEDIATE":"DEFERRED"))
    defer {try? exec("ROLLBACK")}
    func scalar(_ sql:String) throws -> Int {
        var stmt:OpaquePointer?
        defer {sqlite3_finalize(stmt)}
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK,sqlite3_step(stmt) == SQLITE_ROW else {throw WebError.unavailable}
        return Int(sqlite3_column_int64(stmt,0))
    }
    guard try scalar("SELECT count(*) FROM sqlite_master WHERE type='trigger' OR (name='\(table)' AND (type!='table' OR upper(sql) LIKE '%VIRTUAL%'))") == 0 else {throw WebError.unavailable}
    let host = "lower(rtrim(\(column),'.'))"
    let condition = domains.map{"(\(host) = '\($0)' OR \(host) LIKE '%.\($0)')"}.joined(separator:" OR ")
    let filter = " WHERE instr(\(column),char(0))=0 AND ("+condition+")"
    let n = try scalar("SELECT count(*) FROM "+table+filter)
    if remove && n > 0 {
        try exec("DELETE FROM "+table+filter)
        guard sqlite3_changes(db) == n else {throw WebError.unavailable}
        try exec("COMMIT")
    }
    return n
}
struct WebItem:Hashable {
    let path:String
    let name:String
    let firefox:Bool
    let directory:Bool
    let root:String
}
let chromeRoots = ["Google/Chrome","Google/Chrome Beta","Google/Chrome Canary","Google/Chrome Dev","Chromium","BraveSoftware/Brave-Browser","BraveSoftware/Brave-Browser-Beta","Microsoft Edge","Microsoft Edge Beta","Microsoft Edge Canary","Vivaldi","Arc/User Data","Dia/User Data","Yandex/YandexBrowser","com.operasoftware.Opera","com.operasoftware.OperaGX","Sidekick","Thorium","Iridium"]
let firefoxRoots = ["Firefox/Profiles","Firefox Developer Edition/Profiles","LibreWolf/Profiles","zen/Profiles","Waterfox/Profiles","Floorp/Profiles","TorBrowser-Data/Browser/profile.default"]
func siteFolder(_ n:String,ff:Bool)->Bool {
    let pattern = ff ? #"^https?\+\+\+([a-zA-Z0-9.-]+)(?:\+[0-9]+)?(?:\^.*)?$"# : #"^https?_([a-zA-Z0-9.-]+)_[0-9]+\.indexeddb\.(leveldb|blob)$"#
    let r = try! NSRegularExpression(pattern:pattern)
    guard let m = r.firstMatch(in:n,range:NSRange(n.startIndex...,in:n)),let range = Range(m.range(at:1),in:n) else {return false}
    return matchesSite(String(n[range]))
}
struct Profile {
    var files:Scanner
    var web = [WebItem:Int]()
    var browsers = Set<String>()
    var issues = Set<String>()
    var log = [String]()
    var safari = 0
    var accessible = false
    var home:String {files.home}
    var name:String {URL(fileURLWithPath:home).lastPathComponent}
    var local:Int {files.found.filter{$0.removable}.count}
    var manual:Int {files.found.count-local}
    var warnings:Int {issues.count+files.errors.count}
    var total:Int {local+web.count}
    func unlocked(_ item:WebItem)->Bool {
        if item.firefox {
            let path = item.root+"/.parentlock"
            let fd = open(path,O_RDONLY|O_NOFOLLOW)
            if fd >= 0 {
                defer {close(fd)}
                var lock = flock()
                lock.l_type = Int16(F_WRLCK)
                lock.l_whence = Int16(SEEK_SET)
                if fcntl(fd,F_GETLK,&lock) != 0 || lock.l_type != F_UNLCK {return false}
            } else if errno != ENOENT {return false}
        }
        for marker in ["SingletonLock","parent.lock","lock"] {
            var st = stat()
            if lstat(item.root+"/"+marker,&st) == 0 || errno != ENOENT {return false}
        }
        return true
    }
    mutating func inspect(_ dir:String,_ root:String,_ name:String,_ ff:Bool) {
        for suffix in ff ? ["/cookies.sqlite"]:["/Cookies","/Network/Cookies"] {
            let path = dir+suffix
            do {
                guard let kind = try files.check(path) else {continue}
                var st = stat()
                guard kind == S_IFREG,lstat(path,&st) == 0,st.st_nlink == 1 else {throw WebError.unavailable}
                for extra in ["-wal","-shm","-journal"] {
                    if let k = try files.check(path+extra), k != S_IFREG {throw WebError.unavailable}
                }
                let n = try cookies(path,firefox:ff,remove:false)
                if n>0 {web[WebItem(path:path,name:name,firefox:ff,directory:false,root:root)] = n}
            } catch {issues.insert(name+" — не удалось проверить cookie")}
        }
        let d = dir+(ff ? "/storage/default":"/IndexedDB")
        for n in files.names(d) where siteFolder(n,ff:ff) {
            let p = d+"/"+n
            if (try? files.check(p)) == S_IFDIR {
                web[WebItem(path:p,name:name,firefox:ff,directory:true,root:root)] = 1
            } else {issues.insert(name+" — нестандартное хранилище")}
        }
    }
    mutating func scan() {
        web.removeAll(); browsers.removeAll(); issues.removeAll()
        accessible = false
        do {
            guard try files.check(home) == S_IFDIR else {throw WebError.unavailable}
            _ = try files.fm.contentsOfDirectory(atPath:home)
            accessible = true
        } catch {issues.insert("Нет доступа к профилю. Войдите в эту учётную запись.");return}
        files.scan()
        safari = 0
        let container = home+"/Library/Containers/com.apple.Safari/Data/Library"
        var safariPaths = [home+"/Library/Cookies/Cookies.binarycookies",container+"/Cookies/Cookies.binarycookies"]
        for base in [home+"/Library/Safari/Profiles",container+"/Safari/Profiles"] {
            for n in files.names(base) {safariPaths.append(base+"/"+n+"/Cookies/Cookies.binarycookies")}
        }
        var seen = Set<UInt64>()
        for path in safariPaths {
            do {
                guard let kind = try files.check(path) else {continue}
                var st = stat()
                guard kind == S_IFREG,lstat(path,&st) == 0,st.st_size <= 67108864 else {throw WebError.unavailable}
                if !seen.insert(st.st_ino).inserted {continue}
                browsers.insert("Safari")
                safari += try safariCount(Data(contentsOf:URL(fileURLWithPath:path)))
            } catch {issues.insert("Safari — проверьте cookie в настройках браузера")}
        }
        if safari>0 {issues.insert("Safari — найдено cookie: "+String(safari)+". Удалите в настройках Safari.")}
        if files.live && home != NSHomeDirectory() {issues.insert("Связка ключей доступна только при входе в этот профиль")}
        let base = home+"/Library/Application Support/"
        for relative in chromeRoots+firefoxRoots {
            let root = base+relative, ff = firefoxRoots.contains(relative)
            let browser = relative.replacingOccurrences(of:"/Profiles",with:"").replacingOccurrences(of:"/User Data",with:"")
            do {
                guard let kind = try files.check(root) else {continue}
                guard kind == S_IFDIR else {throw WebError.unavailable}
                browsers.insert(browser)
                inspect(root,root,browser,ff)
                for n in files.names(root) {
                    let dir = root+"/"+n
                    guard try files.check(dir) == S_IFDIR else {continue}
                    inspect(dir,ff ? dir:root,browser+" / "+n,ff)
                }
            } catch {issues.insert(browser+" — нет доступа")}
        }
    }
    mutating func clean(_ old:Profile) {
        scan()
        guard accessible else {return}
        let initial = issues.union(files.errors)
        var failed = Set<String>()
        for item in web.keys where old.web[item] != nil {
            do {
                guard unlocked(item) else {failed.insert(item.name+" — закройте браузер и повторите");continue}
                if item.directory {
                    guard try files.check(item.path) == S_IFDIR else {throw WebError.unavailable}
                    try files.fm.removeItem(atPath:item.path)
                } else {
                    guard try files.check(item.path) == S_IFREG else {throw WebError.unavailable}
                    _ = try cookies(item.path,firefox:item.firefox,remove:true)
                }
                log.append("Очищено   "+item.name+" · "+files.label(item.path))
            } catch {failed.insert(item.name+" — не удалось очистить данные")}
        }
        if old.local>0 {log += files.clean(old.files.found)}
        let previous = files.errors
        scan()
        issues.formUnion(initial.union(failed).union(previous).subtracting(files.errors))
        if log.contains(where:{$0.hasPrefix("Ошибка")}) {issues.insert("Не всё удалено. См. подробности.")}
    }
}
func accounts() -> [String] {
    var homes:Set<String> = [NSHomeDirectory()]
    setpwent()
    defer {endpwent()}
    while let p = getpwent()?.pointee {
        guard p.pw_uid >= 500,p.pw_uid != uid_t.max - 1,let dir = p.pw_dir else {continue}
        let h = String(cString:dir)
        if h.hasPrefix("/") && h != "/" && h != "/var/empty" && !h.contains("/../") {homes.insert(h)}
    }
    for n in (try? FileManager.default.contentsOfDirectory(atPath:"/Users")) ?? [] where !n.hasPrefix(".") && n != "Shared" {
        var st = stat()
        if lstat("/Users/"+n,&st) == 0 && st.st_mode & S_IFMT == S_IFDIR {homes.insert("/Users/"+n)}
    }
    return [NSHomeDirectory()]+homes.subtracting([NSHomeDirectory()]).sorted()
}

// Safari stores multiple sites in the same file. Read only the host field.
func safariCount(_ data:Data) throws -> Int {
    func number(_ at:Int,_ big:Bool = false)throws -> Int {
        guard at>=0,at+4<=data.count else {throw WebError.unavailable}
        var n = 0
        for i in 0..<4 {n = n*256+Int(data[at+(big ? i:3-i)])}
        return n
    }
    guard data.prefix(4) == Data("cook".utf8) else {throw WebError.unavailable}
    let pages = try number(4,true)
    var pos = 8+pages*4, result = 0
    guard pos<=data.count else {throw WebError.unavailable}
    for page in 0..<pages {
        let size = try number(8+page*4,true)
        let end = pos+size
        guard size>=8,end<=data.count else {throw WebError.unavailable}
        let count = try number(pos+4)
        guard count*4+8<=size else {throw WebError.unavailable}
        for i in 0..<count {
            let item = pos + (try number(pos+8+4*i))
            let limit = item + (try number(item))
            let start = item + (try number(item+16))
            guard start>=item+20,start<limit,limit<=end,let zero = data[start..<limit].firstIndex(of:0) else {throw WebError.unavailable}
            if matchesSite(String(decoding:data[start..<zero],as:UTF8.self)) {result += 1}
        }
        pos = end
    }
    return result
}
