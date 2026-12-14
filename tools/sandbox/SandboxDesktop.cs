// Provide a display for the guest. No desktop switch, focus or input calls.
using System;
using System.Runtime.InteropServices;
using System.ComponentModel;
public static class JiuDouSandboxSession {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct Startup {
        public int size;
        public string reserved,desktop,title;
        public uint x,y,width,height,xc,yc,attr,flags;
        public short show,reserved2;
        public IntPtr bytes,input,output,error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Proc { public IntPtr process,thread; public uint pid,tid; }
    [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern IntPtr CreateDesktop(string name, IntPtr device,IntPtr mode,uint flags,uint access,IntPtr security);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr handle);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool CreateProcess(string file,string args,IntPtr pa,IntPtr ta,bool inherit,uint flags,
      IntPtr env,string path,ref Startup startup,out Proc process);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h,uint timeout);
    [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h,out uint code);
    public static uint Connect(string cli, Guid session) {
        string desktop="JiuDouSandbox" + session.ToString("N");
        IntPtr h=CreateDesktop(desktop,IntPtr.Zero,IntPtr.Zero,0,0x0002|0x0080|0x0001,IntPtr.Zero);
        if(h==IntPtr.Zero) throw new Win32Exception();
        try {
            Startup s=new Startup();
            s.size=Marshal.SizeOf(s);
            s.desktop=desktop;
            s.flags=1;
            s.show=0;
            Proc p;
            string args="\""+cli+"\" connect --id " + session.ToString("D") + " --raw";
            if(!CreateProcess(cli,args,IntPtr.Zero,IntPtr.Zero,false,0x08000000,IntPtr.Zero,null,ref s,out p)) throw new Win32Exception();
            CloseHandle(p.thread);
            WaitForSingleObject(p.process,9000);
            uint code;
            GetExitCodeProcess(p.process,out code);
            CloseHandle(p.process);
            return code;
        } finally { CloseDesktop(h); }
    }
}
