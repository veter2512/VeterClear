#if SMOKE
using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Collections.Generic;
namespace Veter {
internal static class Smoke {
    static string report="screenshots/result.txt";
    static void Assert(bool ok,string name) {
        if(!ok)throw new Exception(name);
        File.AppendAllText(report,"PASS "+name+Environment.NewLine);
    }
    static void Render(Main w,Result r,string name,bool done=false) {
        w.Display(r,done);w.UpdateLayout();
        var view=(FrameworkElement)w.Content;
        int width=(int)view.ActualWidth,height=(int)view.ActualHeight;
        var bmp=new RenderTargetBitmap(width+56,height+40,96,96,PixelFormats.Pbgra32);
        var visual=new DrawingVisual();
        using(var dc=visual.RenderOpen()){
            dc.DrawRectangle(w.Background,null,new Rect(0,0,width+56,height+40));
            dc.DrawRectangle(new VisualBrush(view),null,new Rect(28,20,width,height));
        }
        bmp.Render(visual);
        var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(bmp));
        using(var file=File.Create("screenshots/"+name+".png"))png.Save(file);
        Assert(!w.Erase.IsEnabled && w.Retry.IsEnabled && w.Details.IsEnabled,name+" safe controls");
    }
    static void Setup(string p,bool ff) {
        Directory.CreateDirectory(Path.GetDirectoryName(p));
        string table=ff?"moz_cookies":"cookies",col=ff?"host":"host_key";
        Db.Open(p,6,db=>{
            Db.Sql(db,"CREATE TABLE "+table+"("+col+" TEXT)");
            Db.Sql(db,"INSERT INTO "+table+" VALUES('.Claude.ai'),('auth.anthropic.com'),('notclaude.ai'),('claude.ai.other.org'),('unrelated.com'),('anthropic.com.fake.com'),('claude.com'),('x.claudeusercontent.com')");
            return 0;
        });
    }
    internal static int Run() {
        string tmp=Path.Combine(Path.GetTempPath(),"VeterClear-"+Guid.NewGuid());
        try {
            Directory.CreateDirectory("screenshots");
            var app=new Application();
            var w=new Main();w.Show();
            var a=Path.Combine(tmp,"Alex");var b=Path.Combine(tmp,"Мария");
            var chrome=Path.Combine(a,@"AppData\Local\Google\Chrome\User Data\Default");
            var ff=Path.Combine(b,@"AppData\Roaming\Mozilla\Firefox\Profiles\p.default");
            string c=Path.Combine(chrome,@"Network\Cookies"), f=Path.Combine(ff,"cookies.sqlite");
            Setup(c,false);Setup(f,true);
            string other=Path.Combine(chrome,@"IndexedDB\https_notclaude.ai_0.indexeddb.leveldb");
            string untouched=Path.Combine(a,@"Projects\app\.claude");
            foreach(string d in new[]{other,untouched,Path.Combine(a,".claude"),Path.Combine(a,@"AppData\Roaming\Claude"),Path.Combine(b,".claude"),Path.Combine(chrome,@"IndexedDB\https_claude.ai_0.indexeddb.leveldb"),Path.Combine(ff,@"storage\default\https+++console.anthropic.com^userContextId=1")})Directory.CreateDirectory(d);
            var engine=new Engine(a,b);
            var r=engine.Scan();
            File.AppendAllLines(report,r.Warnings);
            Assert(r.Items.Count==7 && r.Warnings.Count==0 && r.Users.Count==2,"two profiles, seven items");
            Assert(r.Items.Sum(t=>t.Count)==8,"domain filter");
            Render(w,r,"found");
            w.choices.Keys.First().IsChecked=true;
            Assert(w.Erase.IsEnabled,"explicit choice");
            var onlyCode=r.Items.Where(t=>t.User==a && t.Category==Engine.Code).ToList();
            var partial=engine.Clean(onlyCode);
            Assert(partial.Items.Count==6 && Directory.Exists(Path.Combine(b,".claude")),"selected category only");
            string added=Path.Combine(b,".claude.json");
            File.WriteAllText(added,"{}");
            var after=engine.Clean(partial.Items);
            Assert(after.Items.Count==1 && File.Exists(added),"new file preserved");
            Assert(Directory.Exists(untouched)&&Directory.Exists(other),"projects and unrelated sites preserved");
            foreach(var pair in new[]{new[]{c,"cookies","host_key"},new[]{f,"moz_cookies","host"}})
                Assert(Db.Open(pair[0],1,db=>Db.Sql(db,"SELECT count(*) FROM "+pair[1]+" WHERE "+pair[2]+" IN ('notclaude.ai','claude.ai.other.org','unrelated.com','anthropic.com.fake.com')",true))==4,"preserve other cookies "+pair[1]);
            var empty=engine.Clean(after.Items);
            Assert(empty.Items.Count==0&&empty.Warnings.Count==0,"rescan");
            Assert(engine.Clean(empty.Items).Log.Count==0,"idempotence");
            Render(w,empty,"clean",true);
            using(var locked=new FileStream(c,FileMode.Open,FileAccess.ReadWrite,FileShare.None)){
                var blocked=engine.Scan();
                Assert(blocked.Warnings.Count>0,"locked database");
                w.Width=780;w.Height=620;
                Render(w,blocked,"locked");
            }
            File.WriteAllText(f,"bad database");
            Assert(engine.Scan().Warnings.Count>0,"damaged database");
            File.WriteAllText(added,"{}");
            var changed=engine.Scan();
            File.SetLastWriteTimeUtc(added,DateTime.UtcNow.AddMinutes(-20));
            Assert(engine.Clean(changed.Items).Warnings.Count>0&&File.Exists(added),"changed file");
            var install=Path.Combine(a,@"AppData\Local\Claude");
            Directory.CreateDirectory(install);
            File.WriteAllText(Path.Combine(install,"Update.exe"),"stub");
            var installed=engine.Scan();
            Assert(!installed.Items.Any(t=>t.Path==install)&&installed.Warnings.Any(x=>x.Contains(install)),"installer protected");
            var target=Path.Combine(tmp,"safe");
            Directory.CreateDirectory(target);
            var link=Path.Combine(a,".claude");
            var proc=System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("cmd.exe","/c mklink /J \""+link+"\" \""+target+"\""){UseShellExecute=false,CreateNoWindow=true});
            proc.WaitForExit();
            Assert(proc.ExitCode==0,"junction setup");
            var linked=engine.Scan();
            Assert(!linked.Items.Any(t=>t.Path==link)&&linked.Warnings.Any(x=>x.Contains(link)),"skip junction");
            Directory.Delete(link);
            Db.Open(c,2,db=>Db.Sql(db,"CREATE TRIGGER test AFTER DELETE ON cookies BEGIN DELETE FROM cookies; END"));
            Assert(engine.Scan().Warnings.Any(x=>x.Contains(c)),"skip custom database triggers");
            w.Close();return 0;
        }catch(Exception e){File.AppendAllText(report,e.ToString());return 1;}
        finally{if(Directory.Exists(tmp))Directory.Delete(tmp,true);}
    }
}
}
#endif
