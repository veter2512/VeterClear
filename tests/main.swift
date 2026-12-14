import Foundation
let root = FileManager.default.currentDirectoryPath+"/test-"+UUID().uuidString
let fm = FileManager.default
var s = Scanner(test:root)
let h = s.home
func make(_ p:String) throws { try fm.createDirectory(atPath:p,withIntermediateDirectories:true)}
try make(h+"/.claude/projects/demo")
defer {try? fm.removeItem(atPath:root)}
try make(h+"/Library/Application Support/Claude/test")
try make(h+"/repo/.claude")
try make(h+"/.local/bin")
try make(h+"/.local/share/claude/versions")
try make(root+"/keep/Claude")
try fm.createSymbolicLink(atPath:h+"/Library/Caches",withDestinationPath:root+"/keep")
try fm.createSymbolicLink(atPath:h+"/.local/bin/claude",withDestinationPath:"../share/claude/versions/1")
try fm.createSymbolicLink(atPath:h+"/.claude/ref",withDestinationPath:root+"/keep")
s.scan()
print(s.found,s.errors)
assert(s.found.filter{$0.removable}.count == 4)
let approved = s.found
try make(h+"/.claude.json")
let log = s.clean(approved)
assert(log.count == 4 && s.found.count == 2 && !s.errors.isEmpty)
for path in [root+"/keep/Claude",h+"/repo/.claude",h+"/.claude.json"] {assert(fm.fileExists(atPath:path))}
try fm.removeItem(atPath:h+"/Library/Caches")
_ = s.clean(s.found)
assert(s.errors.isEmpty && s.found.count == 1 && s.clean(s.found).isEmpty)
print("PASS")
import SQLite3
func sql(_ file:String,_ query:String) {
    var db:OpaquePointer?
    precondition(sqlite3_open(file,&db)==SQLITE_OK)
    defer {sqlite3_close(db)}
    precondition(sqlite3_exec(db,query,nil,nil,nil)==SQLITE_OK)
}
for id in ["A","B"] {
    let base = root+"/"+id
    let app = base+"/home/Library/Application Support/"
    let cr = app+"Google/Chrome/Profile 3", ff = app+"Firefox/Profiles/xxx.default"
    let c = cr+"/Network/Cookies", f = ff+"/cookies.sqlite"
    try make(cr+"/Network")
    try make(ff)
    for (path,t,col) in [(c,"cookies","host_key"),(f,"moz_cookies","host")] {
        sql(path,"CREATE TABLE \(t)(\(col) TEXT); INSERT INTO \(t) VALUES('.Claude.ai'),('auth.anthropic.com'),('notclaude.ai'),('claude.ai.other.org'),('unrelated.com'),('anthropic.com.fake.com'),('claude.com'),('x.claudeusercontent.com');")
    }
    let keep = [cr+"/IndexedDB/https_notclaude.ai_0.indexeddb.leveldb",ff+"/storage/default/https+++claude.ai.example.org"]
    let erase = [cr+"/IndexedDB/https_claude.ai_0.indexeddb.leveldb",ff+"/storage/default/https+++console.anthropic.com^userContextId=1"]
    for path in keep+erase {try make(path)}
    var p = Profile(files:Scanner(test:base))
    p.scan()
    print(p.web.count,p.web.values,p.issues,p.files.errors)
    assert(p.web.count == 4 && p.web.values.reduce(0,+)==10)
    try make(app+"Google/Chrome/SingletonLock")
    let before = p
    p.clean(before)
    assert(p.web.count == 2 && !p.issues.isEmpty)
    try fm.removeItem(atPath:app+"Google/Chrome/SingletonLock")
    var q = Profile(files:Scanner(test:base))
    q.clean(p)
    assert(q.web.isEmpty && q.issues.isEmpty)
    for path in keep {assert(fm.fileExists(atPath:path))}
    for path in erase {assert(!fm.fileExists(atPath:path))}
    for (path,t,col) in [(c,"cookies","host_key"),(f,"moz_cookies","host")] {
        sql(path,"CREATE TABLE verify(x INTEGER CHECK(x = 4)); INSERT INTO verify SELECT count(*) FROM \(t) WHERE \(col) IN ('notclaude.ai','claude.ai.other.org','unrelated.com','anthropic.com.fake.com');")
    }
}
print("WEB PASS")
func le(_ i:Int)->[UInt8] {[UInt8(i),0,0,0]}
func sample(_ host:String)->Data {
    let name = Array(host.utf8)+[0]
    let length = 56+name.count
    var buffer = Array("cook".utf8)+[0,0,0,1,0,0,0,UInt8(length+16)]
    buffer += [0,0,1,0]+le(1)+le(16)+le(0)
    buffer += le(length)+Array(repeating:0,count:12)+le(56)
    buffer += Array(repeating:0,count:36)+name
    return Data(buffer)
}
let yes = try safariCount(sample(".claude.ai"))
let no = try safariCount(sample("claude.ai.example.org"))
assert(yes == 1 && no == 0)
for i in 0..<sample(".claude.ai").count {
    assert((try? safariCount(sample(".claude.ai").prefix(i))) == nil)
}
print("SAFARI PASS")
