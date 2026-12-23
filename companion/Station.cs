using System;
using System.IO;
using System.Text;
using System.Net;
using System.Net.Sockets;
using System.Diagnostics;
using System.Threading;
using System.Collections.Generic;
using System.Windows.Forms;

class Station : Form {
    readonly Label status = new Label { Dock=DockStyle.Fill, Padding=new Padding(14) };
    readonly Button stop = new Button { Dock=DockStyle.Bottom, Text="Stop", Height=34, Enabled=false };
    readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer {Interval=500};
    string folder, request, blocked, published;
    readonly DateTime launched = DateTime.UtcNow;
    Process gameProcess;
    string[] access = new string[0];
    DateTime heartbeat;
    StreamServer server;


    Station() {
        Text="Azeroth Listen Along";
        ClientSize=new System.Drawing.Size(330,145);
        Controls.Add(status);
        Controls.Add(stop);
        stop.Click += delegate { EndStation("Stopped. Click Host in WoW to start again."); };
        FormClosed += delegate { timer.Stop(); EndStation("Closed"); };
        timer.Tick += delegate {
            try { TickStation(); }
            catch(Exception ex) { EndStation(ex.Message); }
        };
        status.Text="Start OctoWoW, then click Host in the addon.";
        timer.Start();
    }

    [System.Runtime.InteropServices.DllImport("kernel32.dll")]
    static extern IntPtr OpenProcess(int access, bool inherit, int id);
    [System.Runtime.InteropServices.DllImport("kernel32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
    static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder path, ref int length);
    [System.Runtime.InteropServices.DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);

    static string GameFolder(int id) {
        IntPtr handle=OpenProcess(0x1000,false,id);
        if(handle!=IntPtr.Zero) {
            try {
                int length=32768;
                var path=new StringBuilder(length);
                if(QueryFullProcessImageName(handle,0,path,ref length))
                    return Path.GetDirectoryName(path.ToString());
            } finally { CloseHandle(handle); }
        }
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),"OctoWow");
    }

    void TickStation() {
        if(folder==null) {
            foreach(var game in Process.GetProcessesByName("WoW")) {
                string root=GameFolder(game.Id);
                if(!File.Exists(Path.Combine(root,"Interface","AddOns","AzerothListenAlong","Radio.lua"))) continue;
                gameProcess=game;
                folder=Path.Combine(root,"Imports");
                Directory.CreateDirectory(folder);
                if ((File.GetAttributes(folder) & FileAttributes.ReparsePoint) != 0) { folder=null; return; }
                status.Text="OctoWoW detected. Click Host in the addon.";
                break;
            }
            if(folder==null)return;
        }
        if (gameProcess == null || gameProcess.HasExited) {
            EndStation("Game closed.");
            folder = null;
            return;
        }
        string file = Path.Combine(folder, "ALA6Request.txt");
        string command = "";
        DateTime written = DateTime.MinValue;
        try {
            var info = new FileInfo(file);
            if (info.Exists && info.Length <= 512 && (info.Attributes & FileAttributes.ReparsePoint) == 0) {
                written = info.LastWriteTimeUtc;
                if (written > launched && written <= DateTime.UtcNow &&
                    (DateTime.UtcNow-written).TotalSeconds <= 12)
                    command = File.ReadAllText(file).Trim();
            }
        } catch (IOException) {
            // A concurrent write must not defer the watchdog.
        }
        if (command == "stop" && server != null) { EndStation("Stopped."); return; }
        if (System.Text.RegularExpressions.Regex.IsMatch(command, @"^[0-9]{6,32}( [0-9]{1,10}){0,16}$")) {
            string[] parts = command.Split(' ');
            string id = parts[0];
            if (id != blocked && written > heartbeat) {
                if (request != id) {
                    EndStation("Connecting...");
                    request = id;
                    server = new StreamServer();
                    server.Start();
                    stop.Enabled = true;

                }
                heartbeat = written;
                access = new string[parts.Length - 1];
                Array.Copy(parts, 1, access, 0, access.Length);
            }
        }
        if(server==null)return;
        if((DateTime.UtcNow-heartbeat).TotalSeconds>12) {EndStation("Game disconnected.");return;}
        if(server.Error!=null) {EndStation(server.Error);return;}

        Publish(server.UpdateAccess(access));
        status.Text="Outbound only via ppng.io. HTTP playback. "+server.Info;
    }
    void Publish(string value) {
        if(request==null || value==published)return;
        try {
            string file = Path.Combine(folder, "ALA6Station.txt");
            if (File.Exists(file) && (File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0)
                throw new UnauthorizedAccessException("Unsafe status file.");
            File.WriteAllText(file,request+" "+value,new UTF8Encoding(false));
            published=value;
        } catch(IOException) {}
    }
    void EndStation(string message) {
        if(request!=null) {
            blocked=request;
            try { Publish("stopped"); } catch(UnauthorizedAccessException) {}
        }

        if(server!=null)server.Close();
        server=null;
        request=published=null;
        stop.Enabled=false;
        status.Text=message;
    }
    [STAThread] static void Main(){
        Application.EnableVisualStyles();
        if(MessageBox.Show("Preview. Outgoing uploads to ppng.io. Relay can hear the audio. HTTP listeners and room members can copy links. Enable hosting for this run?", "Azeroth Listen Along", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2)==DialogResult.Yes) Application.Run(new Station());
    }
}

class StreamServer {

    volatile bool closed;
    public volatile string Info="",Error;
    readonly Dictionary<string,Upload> uploads=new Dictionary<string,Upload>();
    public void Start(){new Thread(Broadcast){IsBackground=true}.Start();}
    public void Close(){
        closed=true;
        lock(uploads){
            foreach(var u in uploads.Values)u.Stop();
            uploads.Clear();
        }
    }
    public string UpdateAccess(string[] ids){
        lock(uploads){
            var wanted=new HashSet<string>(ids);
            var result=new StringBuilder("ppng.io");
            foreach(string k in new List<string>(uploads.Keys)){
                Upload u=uploads[k];
                if(wanted.Contains(k)&&(!u.Done||DateTime.UtcNow<u.RetryAt))continue;
                u.Stop();uploads.Remove(k);
            }
            int live=0;
            foreach(string k in wanted){
                if(closed)break;
                Upload u;
                if(!uploads.TryGetValue(k,out u))uploads.Add(k,u=new Upload());
                if(!u.Ready)continue;
                result.Append(" ").Append(k).Append("=").Append(u.Key);
                if(u.Connected){result.Append("+");live++;}
            }
            Info="Receiving "+live+" / "+wanted.Count;
            return result.Append("~").Append(CurrentTrack()).ToString();
        }
    }
    internal void Deliver(byte[] data){
        lock(uploads)foreach(var u in uploads.Values)u.Offer(data);
    }
    volatile Process spotify;
    DateTime nextTitle;
    string track = "";

    internal static string CleanTrack(string text) {
        if (String.IsNullOrWhiteSpace(text) || text.IndexOf(" - ", StringComparison.Ordinal) <= 0)
            return "";
        text = System.Text.RegularExpressions.Regex.Replace(text, @"[\p{C}|~]+", " ").Trim();
        while (Encoding.UTF8.GetByteCount(text) > 160)
            text = text.Substring(0, text.Length - 1);
        return text.Trim();
    }

    string CurrentTrack() {
        Process source = spotify;
        if (source != null && DateTime.UtcNow >= nextTitle) {
            nextTitle = DateTime.UtcNow.AddSeconds(1);
            try {
                source.Refresh();
                track = CleanTrack(source.MainWindowTitle);
            } catch (InvalidOperationException) { track = ""; }
        }
        return track;
    }


    void Capture(){
        Process source=Array.Find(Process.GetProcessesByName("Spotify"),p=>p.MainWindowHandle!=IntPtr.Zero);
        if(source==null)throw new Exception("Open Spotify desktop first.");
        spotify = source;
        using(var encoder=new Encoder()){
            int peak=0,frames=0; double gain=1;
            new Loop().Run(source,()=>closed,delegate(short[] pcm,int n){
                for(int i=0;i<n*2;i++)peak=Math.Max(peak,Math.Abs((int)pcm[i]));
                double target=Math.Max(1,Math.Min(256,4096.0/Math.Max(1,peak)));
                gain=Math.Min(target,gain*Math.Pow(2,n/22050.0));
                for(int j=0;j<n*2;j++)pcm[j]=(short)(pcm[j]*gain);
                int len=encoder.Encode(pcm,n);

                if(len>0){
                    var block=new byte[len];Array.Copy(encoder.buf,block,len);Deliver(block);
                }
                frames+=n;if(frames>=11025)frames=peak=0;
            });
        }
    }
    void Broadcast(){
        try { Capture(); } catch(Exception ex){ if(!closed) Error=ex.Message; }
    }
}

// One outbound TLS upload per listener. No socket accepts connections.
// A slow receiver cannot block capture or the other listeners.
sealed class Upload {
    readonly TcpClient socket=new TcpClient();
    readonly Queue<byte[]> queue=new Queue<byte[]>();
    readonly string key;
    public volatile bool Ready,Connected,Done;
    public DateTime RetryAt;
    public string Key {get{return key;}}
    volatile bool cancelled;
    public Upload(){
        byte[] random=new byte[16];
        using(var rng=System.Security.Cryptography.RandomNumberGenerator.Create())rng.GetBytes(random);
        key=BitConverter.ToString(random).Replace("-","").ToLowerInvariant();
        new Thread(Run){IsBackground=true}.Start();
    }
    public void Stop(){
        cancelled=true;
        lock(queue){queue.Clear();Monitor.PulseAll(queue);}
        socket.Close();
    }
    public void Offer(byte[] data){
        if(!Connected||cancelled)return;
        lock(queue){
            if(queue.Count>=100)queue.Dequeue();
            queue.Enqueue(data);
            Monitor.Pulse(queue);
        }
    }
    static void Write(Stream s,string text){
        var b=Encoding.ASCII.GetBytes(text);
        s.Write(b,0,b.Length);
    }
    void Run(){
        try{
            var ar=socket.BeginConnect("ppng.io",443,null,null);
            using(ar.AsyncWaitHandle)if(!ar.AsyncWaitHandle.WaitOne(8000))return;
            socket.EndConnect(ar);
            socket.SendTimeout=5000;
            socket.ReceiveTimeout=10000;
            using(var tls=new System.Net.Security.SslStream(socket.GetStream(),false)){
                tls.AuthenticateAsClient("ppng.io",null,System.Security.Authentication.SslProtocols.Tls12,true);
                Write(tls,"POST /"+key+".mp3 HTTP/1.1\r\nHost: ppng.io\r\nContent-Type: audio/mpeg\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n");
                var buf=new byte[2048];
                string reply="";
                var timer=Stopwatch.StartNew();
                while(!cancelled&&reply.Length<8192&&timer.Elapsed.TotalSeconds<30){
                    tls.ReadTimeout=Ready?24000:8000;
                    int count=tls.Read(buf,0,buf.Length);
                    if(count==0)return;
                    reply+=Encoding.ASCII.GetString(buf,0,count);
                    if(!reply.Contains("\r\n\r\n"))continue;
                    if(!reply.StartsWith("HTTP/1.1 200 "))return;
                    if(reply.Contains("Waiting for 1 receiver"))Ready=true;
                    if(reply.Contains("Start sending to 1 receiver")){
                        Ready=true;
                        Connected=true;
                        break;
                    }
                }
                if(!Connected)return;
                var batch=new MemoryStream();
                while(!cancelled){
                    byte[] data;
                    lock(queue){
                        if(queue.Count==0)Monitor.Wait(queue,4000);
                        if(cancelled||queue.Count==0)return;
                        data=queue.Dequeue();
                    }
                    batch.Write(data,0,data.Length);
                    if(batch.Length<1500)continue;
                    using(var frame=new MemoryStream()){
                        Write(frame,batch.Length.ToString("x")+"\r\n");
                        batch.WriteTo(frame);
                        Write(frame,"\r\n");
                        tls.Write(frame.GetBuffer(),0,(int)frame.Length);
                    }
                    batch.SetLength(0);
                }
            }
        } catch(Exception){ /* A later update retries with a new key. */ }
        finally{
            Connected=false;
            Ready=false;
            socket.Close();
            RetryAt=DateTime.UtcNow.AddSeconds(6);
            Done=true;
        }
    }
}
