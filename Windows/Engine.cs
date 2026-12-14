using System;
using System.Collections.Generic;
using System.Linq;
using System.Diagnostics;
using System.IO;
using Microsoft.Win32;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
namespace Veter {
internal sealed class Target {
    public string User, Path, Category, Browser, ProcessName;
    public bool Firefox, Cookies;
    public long Stamp;
    public int Count;
    public string Id => User+"|"+Path+"|"+Stamp;
    public string Description => (Browser==null ? "" : Browser+" • ")+(Cookies ? "Cookie × "+Count+" • " : "")+Path;
}
internal sealed class Result {
    public List<string> Users=new List<string>(), Warnings=new List<string>(), Log=new List<string>();
    public List<Target> Items=new List<Target>();
    public HashSet<string> Browsers=new HashSet<string>();
    public void Warn(string message) {if(!Warnings.Contains(message)) Warnings.Add(message);}
}
internal static class Db {
    const string Lib="winsqlite3.dll";
    [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_open_v2(byte[] file,out IntPtr db,int flags,IntPtr vfs);
    [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_close(IntPtr db);
    [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_prepare_v2(IntPtr db,byte[] sql,int size,out IntPtr statement,IntPtr tail);
    [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_step(IntPtr statement);
    [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_column_int(IntPtr statement,int column);
    [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_finalize(IntPtr statement);
    [DllImport(Lib,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_changes(IntPtr db);
    static byte[] Utf(string s)=>Encoding.UTF8.GetBytes(s+"\0");
    internal static int Sql(IntPtr db,string sql,bool scalar=false) {
        IntPtr stmt;
        if(sqlite3_prepare_v2(db,Utf(sql),-1,out stmt,IntPtr.Zero)!=0) throw new IOException("Недоступный формат базы");
        try {
            if(sqlite3_step(stmt)!=(scalar?100:101)) throw new IOException("База занята или повреждена");
            return scalar?sqlite3_column_int(stmt,0):0;
        } finally { sqlite3_finalize(stmt); }
    }
    internal static int Open(string path,int flags,Func<IntPtr,int> action) {
        IntPtr db;
        int code=sqlite3_open_v2(Utf(path),out db,flags,IntPtr.Zero);
        try {
            if(code!=0) throw new IOException("Нет доступа к базе");
            return action(db);
        } finally {if(db!=IntPtr.Zero) sqlite3_close(db);}
    }
    internal static int Visit(Target t,bool erase) {
        foreach(string ext in new[]{"","-journal","-wal","-shm"}) Engine.Check(t.Path+ext);
        return Open(t.Path,erase?2:1,db=>{
            Sql(db,"PRAGMA trusted_schema=OFF");
            Sql(db,erase?"BEGIN IMMEDIATE":"BEGIN");
            string table=t.Firefox?"moz_cookies":"cookies", col=t.Firefox?"host":"host_key";
            if(Sql(db,"SELECT count(*) FROM sqlite_master WHERE type='trigger' OR (name='"+table+"' AND (type!='table' OR upper(sql) LIKE '%VIRTUAL%'))",true)!=0)
                throw new IOException("Нестандартная база");
            string host="lower(rtrim("+col+",'.'))";
            string where=" WHERE instr("+col+",char(0))=0 AND ("+string.Join(" OR ",Engine.Domains.Select(d=>host+"='"+d+"' OR "+host+" LIKE '%."+d+"'"))+")";
            int n=Sql(db,"SELECT count(*) FROM "+table+where,true);
            if(erase && n>0) {
                if(n!=t.Count) throw new IOException("База изменилась");
                Sql(db,"DELETE FROM "+table+where);
                if(sqlite3_changes(db)!=n) throw new IOException("Число записей изменилось");
                Sql(db,"COMMIT");
            }
            return n;
        });
    }
}
internal sealed class Engine {
    public static readonly string[] Domains={"claude.ai","claude.com","anthropic.com","claudeusercontent.com"};
    public const string Desktop="Claude Desktop", Code="Claude Code", Web="Данные сайтов";
    public static readonly string[] Groups={Desktop,Code,Web};
    readonly string[] fixture;
    public Engine(){}
#if SMOKE
    internal Engine(params string[] roots){fixture=roots;}
#endif
    static readonly string[] Roots={
        @"Chrome|Google\Chrome\User Data|chrome",@"Edge|Microsoft\Edge\User Data|msedge",
        @"Brave|BraveSoftware\Brave-Browser\User Data|brave",@"Vivaldi|Vivaldi\User Data|vivaldi",
        @"Яндекс Браузер|Yandex\YandexBrowser\User Data|browser",@"Chromium|Chromium\User Data|chrome",
        @"Opera|Opera Software\Opera Stable|opera",@"Opera GX|Opera Software\Opera GX Stable|opera",
        @"Firefox|Mozilla\Firefox\Profiles|firefox",@"LibreWolf|librewolf\Profiles|librewolf",
        @"Waterfox|Waterfox\Profiles|waterfox",@"Zen|zen\Profiles|zen"};
    public static bool Check(string path) {
        string p=Path.GetFullPath(path);
        if(p.StartsWith(@"\\") || p.Length<4) throw new IOException("Нестандартный путь");
        string part=Path.GetPathRoot(p);
        foreach(var n in p.Substring(part.Length).Split('\\')) {
            part=Path.Combine(part,n);
            try {
                if((File.GetAttributes(part)&FileAttributes.ReparsePoint)!=0) throw new IOException("Ссылка пропущена");
            } catch(FileNotFoundException){return false;}catch(DirectoryNotFoundException){return false;}
        }
        return true;
    }
    static string[] Dirs(string p)=>Check(p)?Directory.GetDirectories(p):Array.Empty<string>();
    IEnumerable<string> Profiles(Result r) {
        if(fixture!=null) return fixture;
        var homes=new HashSet<string>(StringComparer.OrdinalIgnoreCase){Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)};
        try {
            using(var list=Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList")) {
                foreach(var sid in list.GetSubKeyNames().Where(x=>x.StartsWith("S-1-5-21-")||x.StartsWith("S-1-12-1-"))) {
                    using(var key=list.OpenSubKey(sid)) {
                        var home=key?.GetValue("ProfileImagePath") as string;
                        if(!string.IsNullOrEmpty(home)) homes.Add(home);
                    }
                }
            }
        } catch {r.Warn("Не удалось получить все профили Windows");}
        return homes;
    }
    static void Safe(Result r,string context,Action a) {
        try{a();}catch(Exception e){r.Warn(context+" — "+e.Message);}
    }
    static bool Site(string name,bool ff) {
        var m=Regex.Match(name,ff?@"^https?\+\+\+([a-zA-Z0-9.-]+)(?:\+[0-9]+)?(?:\^.*)?$":@"^https?_([a-zA-Z0-9.-]+)_[0-9]+\.indexeddb\.(leveldb|blob)$");
        string h=m.Groups[1].Value.ToLowerInvariant();
        return m.Success && Domains.Any(d=>h==d || h.EndsWith("."+d,StringComparison.Ordinal));
    }
    public Result Scan() {
        var r=new Result();
        foreach(string home in Profiles(r)) {
            string user=Path.GetFileName(home.TrimEnd('\\'));
            r.Users.Add(home);
            Safe(r,user,()=>{
                if(!Check(home)) throw new IOException("Профиль недоступен");
                Directory.GetFileSystemEntries(home);
                void Add(string p,string category,string proc="Claude",string browser=null,bool ff=false,bool cookie=false) {
                    Safe(r,user+" • "+(browser??category)+" • "+p,()=>{
                        if(!Check(p))return;
                        if(category==Desktop && Directory.Exists(p) && (File.Exists(Path.Combine(p,"Update.exe")) || File.Exists(Path.Combine(p,"Claude.exe")))) {
                            r.Warn(p+" — установленное приложение. Используйте Параметры Windows → Приложения.");
                            return;
                        }
                        var t=new Target{User=home,Category=category,Path=p,Browser=browser,ProcessName=proc,Firefox=ff,Cookies=cookie,Stamp=File.GetLastWriteTimeUtc(p).Ticks};
                        if(cookie){t.Count=Db.Visit(t,false);if(t.Count==0)return;}
                        r.Items.Add(t);
                    });
                }
                foreach(var p in new[]{@"AppData\Roaming\Claude",@"AppData\Local\Claude",@"AppData\Local\claude-updater"}) Add(Path.Combine(home,p),Desktop);
                foreach(var p in new[]{".claude",".claude.json",".claude.json.backup",@".cache\claude",@".local\share\claude",@".local\state\claude",@".local\bin\claude.exe",@"AppData\Local\claude-cli",@"AppData\Roaming\Code\User\globalStorage\anthropic.claude-code",@"AppData\Roaming\Cursor\User\globalStorage\anthropic.claude-code"}) Add(Path.Combine(home,p),Code);
                foreach(var editor in new[]{".vscode",".vscode-insiders",".cursor",".windsurf"}) Safe(r,user+" • "+editor,()=>{
                    foreach(var dir in Dirs(Path.Combine(home,editor,"extensions")))
                        if(Regex.IsMatch(Path.GetFileName(dir),@"^anthropic\.claude-code-\d")) Add(dir,Code);
                });
                foreach(var spec in Roots) {
                    var b=spec.Split('|');
                    bool ff=b[1].EndsWith("Profiles");
                    string root=Path.Combine(home,"AppData",ff||b[2]=="opera"?"Roaming":"Local",b[1]);
                    Safe(r,user+" • "+b[0],()=>{
                        if(!Check(root))return;
                        r.Browsers.Add(home+"|"+b[0]);
                        foreach(string dir in Dirs(root).Concat(new[]{root})) {
                            string name=b[0]+" / "+Path.GetFileName(dir);
                            Safe(r,user+" • "+name,()=>{
                                if((File.GetAttributes(dir)&FileAttributes.ReparsePoint)!=0) throw new IOException("Ссылка пропущена");
                                foreach(string rel in ff?new[]{"cookies.sqlite"}:new[]{"Cookies",@"Network\Cookies"})
                                    Add(Path.Combine(dir,rel),Web,b[2],name,ff,true);
                                foreach(string d in Dirs(Path.Combine(dir,ff?@"storage\default":"IndexedDB")))
                                    if(Site(Path.GetFileName(d),ff))Add(d,Web,b[2],name,ff);
                            });
                        }
                    });
                }
            });
        }
        return r;
    }
    static void CheckTree(string dir) {
        foreach(var p in Directory.EnumerateFileSystemEntries(dir)) {
            if(!Check(p)) throw new IOException("Содержимое изменилось");
            if(Directory.Exists(p))CheckTree(p);
        }
    }
    public Result Clean(List<Target> selected) {
        var fresh=Scan();
        var log=new List<string>();
        var processes=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if(fixture==null) foreach(var proc in Process.GetProcesses()) using(proc){try{processes.Add(proc.ProcessName);}catch{}}
        foreach(var old in selected) {
            var t=fresh.Items.FirstOrDefault(x=>x.Id==old.Id && x.Count==old.Count && x.Category==old.Category);
            if(t==null){fresh.Warn("Объект изменился или исчез • "+old.Path);continue;}
            Safe(fresh,t.Path,()=>{
                if(processes.Contains(t.ProcessName)||(t.Category==Code && new[]{"Code","Cursor","Windsurf","node"}.Any(processes.Contains)))
                    throw new IOException("Закройте приложение или редактор и повторите");
                if(!Check(t.Path) || File.GetLastWriteTimeUtc(t.Path).Ticks!=t.Stamp) throw new IOException("Объект изменился");
                if(t.Cookies) Db.Visit(t,true);
                else if(Directory.Exists(t.Path)){CheckTree(t.Path);Directory.Delete(t.Path,true);}
                else File.Delete(t.Path);
                log.Add("Очищено • "+t.Description);
            });
        }
        var result=Scan();
        foreach(string w in fresh.Warnings) result.Warn(w);
        result.Log=log;
        return result;
    }
}
}
