using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media.Imaging;

static class AppIcons
{
    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IImageFactory
    {
        [PreserveSig] int GetImage(System.Drawing.Size size, uint flags, out IntPtr bitmap);
    }
    [DllImport("shell32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
    static extern int SHCreateItemFromParsingName(string path, IntPtr context, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IImageFactory item);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr bitmap);

    static readonly ConcurrentDictionary<string,string> sources=new(StringComparer.OrdinalIgnoreCase);
    static readonly ConcurrentDictionary<string,Task<BitmapSource?>> cache=new(StringComparer.OrdinalIgnoreCase);
    static readonly Lazy<Task> catalog=new(()=>Task.Run(()=>{
        try { AppCatalog.Read((key,path)=>{
            if(path.StartsWith(@"shell:AppsFolder\")){sources[key]=path;return;}
            path=Environment.ExpandEnvironmentVariables(path.Trim().TrimStart('"'));
            int end=path.LastIndexOf(".exe",StringComparison.OrdinalIgnoreCase);
            if(end>=0 && Path.IsPathFullyQualified(path) && !path.StartsWith(@"\\"))
                sources.TryAdd(key,path[..(end+4)]);
        }); } catch(Exception){ /* Running executables can still provide their icons. */ }
    }));
    public static void Observe(string name,Process process)
    {
        if(!sources.ContainsKey(name) && process.MainModule?.FileName is string path && !path.StartsWith(@"\\"))
            sources.TryAdd(name,path);
    }
    static BitmapSource? Load(string path)
    {
        IImageFactory? item=null;
        IntPtr bitmap=IntPtr.Zero;
        try{
            var id=typeof(IImageFactory).GUID;
            if(SHCreateItemFromParsingName(path,IntPtr.Zero,ref id,out item)!=0)return null;
            // SIIGBF_ICONONLY requests the registered icon, never a content thumbnail.
            if(item.GetImage(new System.Drawing.Size(80,80),4,out bitmap)!=0 || bitmap==IntPtr.Zero)return null;
            var source=Imaging.CreateBitmapSourceFromHBitmap(bitmap,IntPtr.Zero,Int32Rect.Empty,BitmapSizeOptions.FromEmptyOptions());
            source.Freeze();
            return source;
        }catch(Exception){return null;}
        finally{
            if(bitmap!=IntPtr.Zero)DeleteObject(bitmap);
            if(item!=null)Marshal.ReleaseComObject(item);
        }
    }
    public static Image View(string app)
    {
        var image=new Image{Width=36,Height=36,Margin=new Thickness(0,0,13,0)};
        Populate(image,app);
        return image;
    }
    static async void Populate(Image image,string app)
    {
        await catalog.Value;
        if(sources.TryGetValue(app,out var path))
            image.Source=await cache.GetOrAdd(path,p=>Task.Run(()=>Load(p)));
        if(image.Source==null)image.Visibility=Visibility.Collapsed;
    }
}
