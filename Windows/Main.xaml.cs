using System;
using System.IO;
using System.Diagnostics;
using System.Threading.Tasks;
using System.Linq;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Media;
using System.Windows.Controls;
using Microsoft.Win32;

namespace Veter {
public partial class Main:Window {
    readonly Engine engine=new Engine();
    internal readonly Dictionary<CheckBox,List<Target>> choices=new Dictionary<CheckBox,List<Target>>();
    string report="";
    public Main(){
        InitializeComponent();
        Height=Math.Min(Height,SystemParameters.WorkArea.Height-35);
        Width=Math.Min(Width,SystemParameters.WorkArea.Width-25);
#if !SMOKE
        Loaded+=async (_,e)=>await Run(null);
#endif
    }
    void Busy(bool clean) {
        Headline.Text=clean?"Очищаем и проверяем повторно…":"Проверяем компьютер…";
        Hint.Text=clean?"Дождитесь результата.":"Ищем локальные данные Claude. Файлы останутся на месте.";
        Symbol.Text="\uE721";Loading.Visibility=Visibility.Visible;
        Users.Text=Sites.Text=Files.Text="—"; Note.Text=""; Summary.Text="";
        Rows.Children.Clear();choices.Clear();
        Retry.IsEnabled=Erase.IsEnabled=Details.IsEnabled=Save.IsEnabled=false;
    }
    bool cleaning;
    protected override void OnClosing(System.ComponentModel.CancelEventArgs e) {
        if(cleaning)e.Cancel=true;
        base.OnClosing(e);
    }
    async Task Run(List<Target> selected) {
        cleaning=selected!=null;
        Busy(cleaning);
        try {
            var result=await Task.Run(()=>selected==null?engine.Scan():engine.Clean(selected));
            Display(result,cleaning);
        } catch(Exception ex) {
            var r=new Result();r.Warn("Проверку не удалось завершить. "+ex.Message);Display(r,false);
        } finally {cleaning=false;}
    }
    List<Target> Selected()=>choices.Where(x=>x.Key.IsChecked==true).SelectMany(x=>x.Value).ToList();
    void RefreshCount() {
        int n=Selected().Count;
        Erase.IsEnabled=n>0;
        Summary.Text=n==0?"Ничего не выбрано":"Выбрано объектов · "+n;
    }
    static TextBlock Label(string s,bool strong=false)=>new TextBlock{Text=s,TextWrapping=TextWrapping.Wrap,FontSize=strong?15:13,FontWeight=strong?FontWeights.SemiBold:FontWeights.Normal,Foreground=strong?Brushes.Black:Brushes.SlateGray,Margin=new Thickness(0,4,0,4)};
    internal void Display(Result r,bool done) {
        Busy(false);
        Loading.Visibility=Visibility.Collapsed;
        Retry.IsEnabled=Save.IsEnabled=Details.IsEnabled=true;
        bool warn=r.Warnings.Any(), any=r.Items.Any();
        Symbol.Text=warn?"\uE7BA":any?"\uE721":"\uE73E";
        Symbol.Foreground=warn?Brushes.Gold:Brushes.Aquamarine;
        Headline.Text=any?(done?"Остались данные Claude":"Найдены данные Claude"):warn?"Проверка неполная":"В проверенных местах данных нет";
        Hint.Text=(done?"Очищено объектов · "+r.Log.Count+". ":"")+(warn?"Есть ограничения ("+r.Warnings.Count+"). Откройте подробности.":any?"Выберите категории и проверьте список перед удалением.":"Очистка не требуется. Проверены известные пути.");
        Users.Text=r.Users.Count.ToString();Files.Text=r.Items.Count(t=>t.Category!=Engine.Web).ToString();Sites.Text=r.Items.Count(t=>t.Category==Engine.Web).ToString();
        foreach(var user in r.Users) {
            var items=r.Items.Where(t=>t.User==user).ToList();
            var username=Path.GetFileName(user);
            var row=new DockPanel{Margin=new Thickness(0,7,0,7)};
            var person=new StackPanel{Width=158,VerticalAlignment=VerticalAlignment.Center};
            person.Children.Add(Label(username,true));
            person.Children.Add(Label(items.Count>0?"Объектов · "+items.Count:warn?"Нет совпадений":"Не найдено"));
            DockPanel.SetDock(person,Dock.Left);row.Children.Add(person);
            var categories=new WrapPanel{VerticalAlignment=VerticalAlignment.Center};
            foreach(string group in Engine.Groups) {
                var chunk=items.Where(t=>t.Category==group).ToList();
                if(chunk.Count==0)continue;
                var box=new CheckBox{Content=group+"  ·  "+chunk.Count,Margin=new Thickness(0,5,18,5),ToolTip=string.Join("\n",chunk.Take(6).Select(t=>t.Description)),IsChecked=false};
                choices[box]=chunk;box.Checked+=(_,e)=>RefreshCount();box.Unchecked+=(_,e)=>RefreshCount();
                categories.Children.Add(box);
            }
            row.Children.Add(categories);
            Rows.Children.Add(row);
            if(user!=r.Users.Last())Rows.Children.Add(new Border{Height=1,Background=Brushes.WhiteSmoke});
        }
        if(warn)Rows.Children.Add(Label("Закройте запущенные приложения и повторите проверку. Недоступные профили проверьте из соответствующей учётной записи."));
        if(!any&&!warn)Rows.Children.Add(Label("Найдено браузеров по профилям · "+r.Browsers.Count+". История посещений и сохранённые пароли не проверяются."));
        Note.Text="Удаление без корзины. Закройте Claude, редакторы и браузеры. Проверяем cookie и отдельные папки сайтов Claude и Anthropic.";
        report=string.Join(Environment.NewLine,new[]{"VeterClear · "+DateTime.Now,Headline.Text,Hint.Text,"Профили Windows"}.Concat(r.Users).Concat(new[]{"Браузеры"}).Concat(r.Browsers).Concat(new[]{"Найдено"}).Concat(r.Items.Select(t=>t.Description)).Concat(new[]{"Ограничения"}).Concat(r.Warnings).Concat(r.Log));
        RefreshCount();
    }
    async void Scan(object sender,RoutedEventArgs e)=>await Run(null);
    async void Clean(object sender,RoutedEventArgs e) {
        var selected=Selected();
        if(selected.Count==0)return;
        var list=string.Join(Environment.NewLine,selected.Select(x=>x.Description));
        if(Dialog("Удалить выбранное безвозвратно?", "Папки удаляются со всем содержимым. Возможна потеря настроек, чатов, навыков и входа на сайты. Продолжайте с согласия владельцев и после резервного копирования.",list,true))
            await Run(selected);
    }
    bool Dialog(string title,string hint,string text,bool confirm) {
        var dialog=new Window{Owner=this,Title=title,Width=690,Height=Math.Min(505,ActualHeight),WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=Background};
        var layout=new DockPanel{Margin=new Thickness(20)};
        var top=Label(hint,true);DockPanel.SetDock(top,Dock.Top);layout.Children.Add(top);
        var buttons=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,14,0,0)};
        DockPanel.SetDock(buttons,Dock.Bottom);layout.Children.Add(buttons);
        var cancel=new Button{Content=confirm?"Отмена":"Закрыть",IsDefault=true,Padding=new Thickness(16,9,16,9)};
        dialog.PreviewKeyDown+=(sender,args)=>{if(args.Key==System.Windows.Input.Key.Escape){args.Handled=true;dialog.DialogResult=false;}};
        cancel.Click+=(_,e)=>dialog.DialogResult=false;buttons.Children.Add(cancel);
        if(confirm) {
            var yes=new Button{Content="Удалить и проверить",Background=Brushes.Firebrick,Foreground=Brushes.White,Padding=cancel.Padding,Margin=new Thickness(10,0,0,0)};
            yes.Click+=(_,e)=>dialog.DialogResult=true;buttons.Children.Add(yes);
        }
        layout.Children.Add(new TextBox{Text=text,IsReadOnly=true,TextWrapping=TextWrapping.Wrap,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,Padding=new Thickness(10),Margin=new Thickness(0,12,0,0)});
        dialog.Content=layout; return dialog.ShowDialog()==true;
    }
    void ShowDetails(object sender,RoutedEventArgs e)=>Dialog("Отчёт VeterClear","Пути могут содержать личные данные. Не публикуйте отчёт без проверки.",report,false);
    void SaveReport(object sender,RoutedEventArgs e) {
        var picker=new SaveFileDialog{FileName="VeterClear-"+DateTime.Now.ToString("yyyyMMdd-HHmmss")+".txt",Filter="Текстовый отчёт|*.txt"};
        try{if(picker.ShowDialog(this)==true) File.WriteAllText(picker.FileName,report,System.Text.Encoding.UTF8);}
        catch(Exception ex){MessageBox.Show(this,ex.Message);}
    }
    void Help(object sender,RoutedEventArgs e) {
        try{Process.Start(new ProcessStartInfo("https://t.me/veter_29"){UseShellExecute=true});}catch{MessageBox.Show("Telegram · @veter_29");}
    }
}
internal static class Program {
    [STAThread] public static int Main(){
#if SMOKE
        return Smoke.Run();
#else
        return new Application().Run(new Veter.Main());
#endif
    }
}
}
