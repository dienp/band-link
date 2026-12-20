using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
namespace BandLink {
  public static class Radio {
    [StructLayout(LayoutKind.Sequential)]
    struct Search {
      public int size, authenticated, remembered, unknown, connected, inquiry;
      public byte duration;
      public IntPtr radio;
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct Device {
      public int size;
      public ulong address;
      public uint deviceClass;
      public int connected, remembered, authenticated;
      [MarshalAs(UnmanagedType.ByValArray, SizeConst=16)] public ushort[] times;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst=248)] public string name;
    }
    [DllImport("bthprops.cpl", SetLastError=true)]
    static extern IntPtr BluetoothFindFirstDevice(ref Search search,ref Device device);
    [DllImport("bthprops.cpl", SetLastError=true)]
    static extern bool BluetoothFindNextDevice(IntPtr handle,ref Device device);
    [DllImport("bthprops.cpl")]
    static extern bool BluetoothFindDeviceClose(IntPtr handle);
    public static List<Device> Find(byte units) {
      var scan = new Search { size=Marshal.SizeOf(typeof(Search)), authenticated=1, remembered=1,
        unknown=1, connected=1, inquiry=1, duration=units };
      var item = new Device { size=Marshal.SizeOf(typeof(Device)) };
      var result = new List<Device>();
      var handle = BluetoothFindFirstDevice(ref scan,ref item);
      if (handle == IntPtr.Zero) {
        int code = Marshal.GetLastWin32Error();
        if (code != 259) throw new System.ComponentModel.Win32Exception(code);
        return result;
      }
      try {
        do { result.Add(item); } while(BluetoothFindNextDevice(handle,ref item));
      } finally { BluetoothFindDeviceClose(handle); }
      return result;
    }
  }
}
