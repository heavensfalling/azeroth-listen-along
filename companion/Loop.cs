using System;
using System.Runtime.InteropServices;
using System.Threading;
using System.Diagnostics;

[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.AssemblyDirectory | DllImportSearchPath.System32)]

[ComImport,Guid("72A22D78-CDE4-431D-B8CC-843A71199B6D"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface Operation { void GetActivateResult(out int hr,[MarshalAs(UnmanagedType.IUnknown)]out object obj); }
[Guid("41D949AB-9862-444A-80F6-C261334DA5EB"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface Done { void ActivateCompleted(Operation op); }
[Guid("94EA2B94-E9CC-49E0-C0FF-EE64CA8F5B90"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface Agile {}
[ComImport,Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface Audio {
 void Initialize(int mode,int flags,long duration,long periodicity,IntPtr fmt,IntPtr session);
 void Size(); void Latency(); void Padding(); void Supported(); void Format(); void Period();
 void Start(); void Stop(); void Reset(); void Event();
 void GetService(ref Guid id,[MarshalAs(UnmanagedType.IUnknown)]out object service);
}
[ComImport,Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface Reader {
 void GetBuffer(out IntPtr data,out int frames,out int flags,IntPtr a,IntPtr b);
 void ReleaseBuffer(int frames);
 void Next(out int frames);
}
[ComVisible(true),ClassInterface(ClassInterfaceType.None)]
public class Loop : Done, Agile {
 [DllImport("Mmdevapi.dll",CharSet=CharSet.Unicode,ExactSpelling=true)]
 static extern int ActivateAudioInterfaceAsync(string path,ref Guid iid,IntPtr pv,Done done,out Operation op);
 object device; Exception error;
 ManualResetEvent ready=new ManualResetEvent(false);
 public void ActivateCompleted(Operation op){
  try{int hr;op.GetActivateResult(out hr,out device);Marshal.ThrowExceptionForHR(hr);}
  catch(Exception e){error=e;}finally{ready.Set();}
 }
 public void Run(Process app,Func<bool> stop,Action<short[],int> consume){
  IntPtr mem=Marshal.AllocCoTaskMem(64);
  object service=null;
  try{
   Marshal.Copy(new byte[64],0,mem,64);
   Marshal.WriteInt16(mem,65);Marshal.WriteInt32(mem,8,12);Marshal.WriteIntPtr(mem,16,IntPtr.Add(mem,24));
   Marshal.WriteInt32(mem,24,1);Marshal.WriteInt32(mem,28,app.Id);
   Operation op;Guid id=typeof(Audio).GUID;
   Marshal.ThrowExceptionForHR(ActivateAudioInterfaceAsync(@"VAD\Process_Loopback",ref id,mem,this,out op));
   if(!ready.WaitOne(5000))throw new Exception("Windows audio activation timed out.");
   GC.KeepAlive(op);
   if(error!=null)throw error;
   Audio audio=(Audio)device;
   IntPtr fmt=IntPtr.Add(mem,40);
   Marshal.Copy(new int[]{0x20001,44100,176400,0x100004,0},0,fmt,5);
   audio.Initialize(0,unchecked((int)0x80020000),200000,0,fmt,IntPtr.Zero);
   id=typeof(Reader).GUID;audio.GetService(ref id,out service);
   Reader reader=(Reader)service;
   short[] samples=new short[88200];
   audio.Start();
   try{
    while(!stop()){
     if(app.HasExited)throw new Exception("Source closed. Restart capture.");
     int n,flags;IntPtr ptr;
     reader.Next(out n);
     if(n==0){Thread.Sleep(4);continue;}
     reader.GetBuffer(out ptr,out n,out flags,IntPtr.Zero,IntPtr.Zero);
     try{
      if((flags&2)!=0)Array.Clear(samples,0,n*2);
      else Marshal.Copy(ptr,samples,0,n*2);
     }finally{reader.ReleaseBuffer(n);}
     consume(samples,n);
    }
   }finally{audio.Stop();}
  }finally{
   if(service!=null)Marshal.ReleaseComObject(service);
   if(device!=null)Marshal.ReleaseComObject(device);
   Marshal.FreeCoTaskMem(mem);
  }
 }
}
class Encoder : IDisposable {
 const string dll="libmp3lame.64.dll";
 [DllImport(dll)]static extern IntPtr lame_init();
 [DllImport(dll)]static extern int lame_set_brate(IntPtr p,int rate);
 [DllImport(dll)]static extern int lame_set_disable_reservoir(IntPtr p,int value);
 [DllImport(dll)]static extern int lame_init_params(IntPtr p);
 [DllImport(dll)]static extern int lame_encode_buffer_interleaved(IntPtr p,short[] data,int n,byte[] buf,int size);
 [DllImport(dll)]static extern int lame_close(IntPtr p);
 IntPtr p=lame_init();
 public byte[] buf=new byte[70000];
 public Encoder(){
  if(p==IntPtr.Zero||lame_set_brate(p,160)<0||lame_set_disable_reservoir(p,1)<0||lame_init_params(p)<0)throw new Exception("Encoder initialization failed.");
 }
 public int Encode(short[] data,int n){
  int size=lame_encode_buffer_interleaved(p,data,n,buf,buf.Length);
  if(size<0)throw new Exception("Encoding failed.");
  return size;
 }
 public void Dispose(){lame_close(p);}
}