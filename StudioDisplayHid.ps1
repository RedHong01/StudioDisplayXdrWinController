[CmdletBinding()]
param(
    [ValidateRange(0,100)]
    [int]$SetPercent,
    [switch]$GetPercent
)

$ErrorActionPreference = "Stop"

if (-not ("StudioDisplayHid" -as [type])) {
    $hidTypeDefinition = @"
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class StudioDisplayHid
{
    private const uint DIGCF_PRESENT = 0x00000002;
    private const uint DIGCF_DEVICEINTERFACE = 0x00000010;
    private const uint SPDRP_HARDWAREID = 0x00000001;
    private const int HIDP_STATUS_SUCCESS = 0x00110000;

    private const uint GENERIC_READ = 0x80000000;
    private const uint GENERIC_WRITE = 0x40000000;
    private const uint FILE_SHARE_READ = 0x00000001;
    private const uint FILE_SHARE_WRITE = 0x00000002;
    private const uint OPEN_EXISTING = 3;

    private static readonly string VidString = "VID_05AC";
    private static readonly string XdrPidString = "PID_1116";
    private static readonly string OlderPidString = "PID_1114";
    private static readonly string InterfaceString = "MI_07";

    private static SafeFileHandle deviceHandle;
    private static IntPtr preparsedData = IntPtr.Zero;
    private static ushort inputReportLength;
    private static ushort featureReportLength;
    private static ushort inputUsagePage;
    private static ushort inputUsage;
    private static byte inputReportId;
    private static ushort featureUsagePage;
    private static ushort featureUsage;
    private static byte featureReportId;
    private static int inputRawMin;
    private static int inputRawMax = 60000;
    private static int featureRawMin;
    private static int featureRawMax = 60000;

    [StructLayout(LayoutKind.Sequential)]
    private struct SP_DEVINFO_DATA
    {
        public uint cbSize;
        public Guid ClassGuid;
        public uint DevInst;
        public IntPtr Reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SP_DEVICE_INTERFACE_DATA
    {
        public uint cbSize;
        public Guid InterfaceClassGuid;
        public uint Flags;
        public IntPtr Reserved;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    private struct SP_DEVICE_INTERFACE_DETAIL_DATA
    {
        public uint cbSize;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 1024)]
        public string DevicePath;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct HIDP_CAPS
    {
        public short Usage;
        public short UsagePage;
        public short InputReportByteLength;
        public short OutputReportByteLength;
        public short FeatureReportByteLength;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 17)]
        public short[] Reserved;
        public short NumberLinkCollectionNodes;
        public short NumberInputButtonCaps;
        public short NumberInputValueCaps;
        public short NumberInputDataIndices;
        public short NumberOutputButtonCaps;
        public short NumberOutputValueCaps;
        public short NumberOutputDataIndices;
        public short NumberFeatureButtonCaps;
        public short NumberFeatureValueCaps;
        public short NumberFeatureDataIndices;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct HIDP_RANGE_CAPS
    {
        public ushort UsageMin;
        public ushort UsageMax;
        public ushort StringMin;
        public ushort StringMax;
        public ushort DesignatorMin;
        public ushort DesignatorMax;
        public ushort DataIndexMin;
        public ushort DataIndexMax;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct HIDP_NOTRANGE_CAPS
    {
        public ushort Usage;
        public ushort Reserved1;
        public ushort StringIndex;
        public ushort Reserved2;
        public ushort DesignatorIndex;
        public ushort Reserved3;
        public ushort DataIndex;
        public ushort Reserved4;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct HIDP_CAPS_UNION
    {
        [FieldOffset(0)]
        public HIDP_RANGE_CAPS Range;
        [FieldOffset(0)]
        public HIDP_NOTRANGE_CAPS NotRange;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct HIDP_VALUE_CAPS
    {
        public ushort UsagePage;
        public byte ReportID;
        [MarshalAs(UnmanagedType.U1)]
        public bool IsAlias;
        public ushort BitField;
        public ushort LinkCollection;
        public ushort LinkUsage;
        public ushort LinkUsagePage;
        [MarshalAs(UnmanagedType.U1)]
        public bool IsRange;
        [MarshalAs(UnmanagedType.U1)]
        public bool IsStringRange;
        [MarshalAs(UnmanagedType.U1)]
        public bool IsDesignatorRange;
        [MarshalAs(UnmanagedType.U1)]
        public bool IsAbsolute;
        [MarshalAs(UnmanagedType.U1)]
        public bool HasNull;
        public byte Reserved;
        public ushort BitSize;
        public ushort ReportCount;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 5)]
        public ushort[] Reserved2;
        public uint UnitsExp;
        public uint Units;
        public int LogicalMin;
        public int LogicalMax;
        public int PhysicalMin;
        public int PhysicalMax;
        public HIDP_CAPS_UNION Caps;
    }

    private enum HIDP_REPORT_TYPE
    {
        HidP_Input = 0,
        HidP_Output = 1,
        HidP_Feature = 2
    }

    [DllImport("hid.dll")]
    private static extern void HidD_GetHidGuid(out Guid hidGuid);

    [DllImport("hid.dll", SetLastError = true)]
    private static extern bool HidD_GetPreparsedData(SafeFileHandle hObject, out IntPtr preparsedData);

    [DllImport("hid.dll", SetLastError = true)]
    private static extern bool HidD_FreePreparsedData(IntPtr preparsedData);

    [DllImport("hid.dll", SetLastError = true)]
    private static extern bool HidD_GetInputReport(SafeFileHandle hidDeviceObject, byte[] reportBuffer, int reportBufferLength);

    [DllImport("hid.dll", SetLastError = true)]
    private static extern bool HidD_GetFeature(SafeFileHandle hidDeviceObject, byte[] reportBuffer, int reportBufferLength);

    [DllImport("hid.dll", SetLastError = true)]
    private static extern bool HidD_SetFeature(SafeFileHandle hidDeviceObject, byte[] reportBuffer, int reportBufferLength);

    [DllImport("hid.dll")]
    private static extern int HidP_GetCaps(IntPtr preparsedData, out HIDP_CAPS capabilities);

    [DllImport("hid.dll")]
    private static extern int HidP_GetValueCaps(HIDP_REPORT_TYPE reportType, [Out] HIDP_VALUE_CAPS[] valueCaps, ref ushort valueCapsLength, IntPtr preparsedData);

    [DllImport("hid.dll")]
    private static extern int HidP_GetUsageValue(HIDP_REPORT_TYPE reportType, ushort usagePage, ushort linkCollection, ushort usage, out uint usageValue, IntPtr preparsedData, byte[] report, ushort reportLength);

    [DllImport("hid.dll")]
    private static extern int HidP_SetUsageValue(HIDP_REPORT_TYPE reportType, ushort usagePage, ushort linkCollection, ushort usage, uint usageValue, IntPtr preparsedData, byte[] report, ushort reportLength);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern IntPtr SetupDiGetClassDevs(ref Guid classGuid, IntPtr enumerator, IntPtr hwndParent, uint flags);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern bool SetupDiEnumDeviceInfo(IntPtr deviceInfoSet, uint memberIndex, ref SP_DEVINFO_DATA deviceInfoData);

    [DllImport("setupapi.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern bool SetupDiGetDeviceRegistryProperty(IntPtr deviceInfoSet, ref SP_DEVINFO_DATA deviceInfoData, uint property, out uint propertyRegDataType, byte[] propertyBuffer, uint propertyBufferSize, out uint requiredSize);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern bool SetupDiEnumDeviceInterfaces(IntPtr deviceInfoSet, IntPtr deviceInfoData, ref Guid interfaceClassGuid, uint memberIndex, ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData);

    [DllImport("setupapi.dll", SetLastError = true, EntryPoint = "SetupDiEnumDeviceInterfaces")]
    private static extern bool SetupDiEnumDeviceInterfacesForDevice(IntPtr deviceInfoSet, ref SP_DEVINFO_DATA deviceInfoData, ref Guid interfaceClassGuid, uint memberIndex, ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData);

    [DllImport("setupapi.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr deviceInfoSet, ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData, ref SP_DEVICE_INTERFACE_DETAIL_DATA deviceInterfaceDetailData, uint deviceInterfaceDetailDataSize, out uint requiredSize, IntPtr deviceInfoData);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern bool SetupDiDestroyDeviceInfoList(IntPtr deviceInfoSet);

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern SafeFileHandle CreateFile(string fileName, uint desiredAccess, uint shareMode, IntPtr securityAttributes, uint creationDisposition, uint flagsAndAttributes, IntPtr templateFile);

    private static void CleanupState()
    {
        if (preparsedData != IntPtr.Zero)
        {
            HidD_FreePreparsedData(preparsedData);
            preparsedData = IntPtr.Zero;
        }

        if (deviceHandle != null)
        {
            if (!deviceHandle.IsClosed)
            {
                deviceHandle.Close();
            }

            deviceHandle.Dispose();
            deviceHandle = null;
        }

        inputReportLength = 0;
        featureReportLength = 0;
        inputUsagePage = 0;
        inputUsage = 0;
        inputReportId = 0;
        featureUsagePage = 0;
        featureUsage = 0;
        featureReportId = 0;
        inputRawMin = 0;
        inputRawMax = 60000;
        featureRawMin = 0;
        featureRawMax = 60000;
    }

    private static int FindBrightnessInputValueCapIndex(HIDP_VALUE_CAPS[] caps, ushort count)
    {
        int fallbackIndex = -1;

        for (int index = 0; index < count; index++)
        {
            HIDP_VALUE_CAPS cap = caps[index];
            if (cap.ReportCount != 1 || cap.IsRange)
            {
                continue;
            }

            bool hasBrightnessRange = cap.LogicalMin <= 1000 && cap.LogicalMax >= 20000;
            bool appleVendorUsage = cap.UsagePage >= 0xFF00 && cap.UsagePage <= 0xFFFF;
            bool knownStudioBrightnessUsage = cap.Caps.NotRange.Usage == 0x0037 || cap.Caps.NotRange.Usage == 0x0010;
            bool knownStudioBrightnessPage = cap.UsagePage == 0x0082 || appleVendorUsage;

            if (hasBrightnessRange && knownStudioBrightnessPage && knownStudioBrightnessUsage)
            {
                return index;
            }

            if (hasBrightnessRange && appleVendorUsage && fallbackIndex < 0)
            {
                fallbackIndex = index;
            }

            if (hasBrightnessRange && fallbackIndex < 0)
            {
                fallbackIndex = index;
            }
        }

        return fallbackIndex;
    }

    private static int FindBrightnessFeatureValueCapIndex(HIDP_VALUE_CAPS[] caps, ushort count)
    {
        int fallbackIndex = -1;

        for (int index = 0; index < count; index++)
        {
            HIDP_VALUE_CAPS cap = caps[index];
            if (cap.ReportCount != 1 || cap.IsRange)
            {
                continue;
            }

            bool hasBrightnessRange = cap.LogicalMin <= 1000 && cap.LogicalMax >= 20000;
            bool appleVendorUsage = cap.UsagePage >= 0xFF00 && cap.UsagePage <= 0xFFFF;
            bool knownStudioBrightnessUsage = cap.Caps.NotRange.Usage == 0x0037 || cap.Caps.NotRange.Usage == 0x0010;
            bool knownStudioBrightnessPage = cap.UsagePage == 0x0082 || appleVendorUsage;

            if (hasBrightnessRange && knownStudioBrightnessPage && knownStudioBrightnessUsage)
            {
                return index;
            }

        }

        return fallbackIndex;
    }

    private static string DescribeValueCaps(HIDP_VALUE_CAPS[] caps, ushort count)
    {
        string description = "";
        for (int index = 0; index < count; index++)
        {
            HIDP_VALUE_CAPS cap = caps[index];
            ushort usage = cap.IsRange ? cap.Caps.Range.UsageMin : cap.Caps.NotRange.Usage;
            if (description.Length > 0)
            {
                description += " ";
            }

            description += String.Format(
                "#{0}:RID={1},UP=0x{2:X4},U=0x{3:X4},Range={4},Count={5},Bit={6},Logical={7}-{8}",
                index,
                cap.ReportID,
                cap.UsagePage,
                usage,
                cap.IsRange,
                cap.ReportCount,
                cap.BitSize,
                cap.LogicalMin,
                cap.LogicalMax);
        }

        return description;
    }


    public static void Reset()
    {
        CleanupState();
    }

    public static void EnsureInitialized()
    {
        if (deviceHandle != null && !deviceHandle.IsInvalid && !deviceHandle.IsClosed)
        {
            return;
        }

        CleanupState();

        Guid hidGuid;
        HidD_GetHidGuid(out hidGuid);

        IntPtr infoSet = SetupDiGetClassDevs(ref hidGuid, IntPtr.Zero, IntPtr.Zero, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
        if (infoSet == IntPtr.Zero || infoSet.ToInt64() == -1)
        {
            throw new Win32Exception(Marshal.GetLastWin32Error(), "SetupDiGetClassDevs failed.");
        }

        try
        {
            Exception lastCandidateError = null;

            // An older Studio Display counts only where there is no XDR, because each display keeps its own brightness.
            string pidString = XdrPidString;
            bool displayFound = false;
            for (uint index = 0; ; index++)
            {
                SP_DEVINFO_DATA deviceInfo = new SP_DEVINFO_DATA();
                deviceInfo.cbSize = (uint)Marshal.SizeOf(typeof(SP_DEVINFO_DATA));

                if (!SetupDiEnumDeviceInfo(infoSet, index, ref deviceInfo))
                {
                    int lastError = Marshal.GetLastWin32Error();
                    if (lastError != 259)
                    {
                        throw new Win32Exception(lastError, "SetupDiEnumDeviceInfo failed.");
                    }

                    if (pidString == OlderPidString || displayFound)
                    {
                        break;
                    }

                    pidString = OlderPidString;
                    index = uint.MaxValue; // The loop begins again.
                    continue;
                }

                uint propertyType;
                uint requiredSize;
                byte[] propertyBuffer = new byte[1024];
                if (!SetupDiGetDeviceRegistryProperty(infoSet, ref deviceInfo, SPDRP_HARDWAREID, out propertyType, propertyBuffer, (uint)propertyBuffer.Length, out requiredSize))
                {
                    continue;
                }

                string hardwareId = System.Text.Encoding.Unicode.GetString(propertyBuffer).ToUpperInvariant();
                if (hardwareId.IndexOf(VidString, StringComparison.OrdinalIgnoreCase) < 0 ||
                    hardwareId.IndexOf(pidString, StringComparison.OrdinalIgnoreCase) < 0)
                {
                    continue;
                }

                displayFound = true;
                if (hardwareId.IndexOf(InterfaceString, StringComparison.OrdinalIgnoreCase) < 0)
                {
                    continue;
                }

                for (uint interfaceIndex = 0; ; interfaceIndex++)
                {
                    SP_DEVICE_INTERFACE_DATA interfaceData = new SP_DEVICE_INTERFACE_DATA();
                    interfaceData.cbSize = (uint)Marshal.SizeOf(typeof(SP_DEVICE_INTERFACE_DATA));
                    if (!SetupDiEnumDeviceInterfacesForDevice(infoSet, ref deviceInfo, ref hidGuid, interfaceIndex, ref interfaceData))
                    {
                        int interfaceError = Marshal.GetLastWin32Error();
                        if (interfaceError == 259)
                        {
                            break;
                        }

                        lastCandidateError = new Win32Exception(interfaceError, "SetupDiEnumDeviceInterfaces failed.");
                        break;
                    }

                    SP_DEVICE_INTERFACE_DETAIL_DATA detailData = new SP_DEVICE_INTERFACE_DETAIL_DATA();
                    detailData.cbSize = (uint)(IntPtr.Size == 8 ? 8 : 5);

                    if (!SetupDiGetDeviceInterfaceDetail(infoSet, ref interfaceData, ref detailData, (uint)Marshal.SizeOf(typeof(SP_DEVICE_INTERFACE_DETAIL_DATA)), out requiredSize, IntPtr.Zero))
                    {
                        lastCandidateError = new Win32Exception(Marshal.GetLastWin32Error(), "SetupDiGetDeviceInterfaceDetail failed.");
                        continue;
                    }

                    try
                    {
                        deviceHandle = CreateFile(detailData.DevicePath, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, IntPtr.Zero, OPEN_EXISTING, 0, IntPtr.Zero);
                        if (deviceHandle == null || deviceHandle.IsInvalid)
                        {
                            throw new Win32Exception(Marshal.GetLastWin32Error(), "CreateFile failed.");
                        }

                        if (!HidD_GetPreparsedData(deviceHandle, out preparsedData))
                        {
                            throw new Win32Exception(Marshal.GetLastWin32Error(), "HidD_GetPreparsedData failed.");
                        }

                        HIDP_CAPS caps;
                        int capsStatus = HidP_GetCaps(preparsedData, out caps);
                        if (capsStatus != HIDP_STATUS_SUCCESS)
                        {
                            throw new InvalidOperationException("HidP_GetCaps failed.");
                        }

                        inputReportLength = (ushort)caps.InputReportByteLength;
                        featureReportLength = (ushort)caps.FeatureReportByteLength;

                        HIDP_VALUE_CAPS[] inputCaps = new HIDP_VALUE_CAPS[8];
                        ushort inputCapsLength = (ushort)inputCaps.Length;
                        int inputStatus = HidP_GetValueCaps(HIDP_REPORT_TYPE.HidP_Input, inputCaps, ref inputCapsLength, preparsedData);
                        if (inputStatus != HIDP_STATUS_SUCCESS || inputCapsLength == 0)
                        {
                            throw new InvalidOperationException("Input value caps are not valid.");
                        }

                        HIDP_VALUE_CAPS[] featureCaps = new HIDP_VALUE_CAPS[8];
                        ushort featureCapsLength = (ushort)featureCaps.Length;
                        int featureStatus = HidP_GetValueCaps(HIDP_REPORT_TYPE.HidP_Feature, featureCaps, ref featureCapsLength, preparsedData);
                        if (featureStatus != HIDP_STATUS_SUCCESS || featureCapsLength == 0)
                        {
                            throw new InvalidOperationException("Feature value caps are not valid.");
                        }

                        int inputIndex = FindBrightnessInputValueCapIndex(inputCaps, inputCapsLength);
                        int featureIndex = FindBrightnessFeatureValueCapIndex(featureCaps, featureCapsLength);
                        if (inputIndex < 0 || featureIndex < 0)
                        {
                            throw new InvalidOperationException(
                                "Brightness value caps were not found. Input caps: " + DescribeValueCaps(inputCaps, inputCapsLength) +
                                " Feature caps: " + DescribeValueCaps(featureCaps, featureCapsLength));
                        }

                        inputReportId = inputCaps[inputIndex].ReportID;
                        inputUsagePage = inputCaps[inputIndex].UsagePage;
                        inputUsage = inputCaps[inputIndex].Caps.NotRange.Usage;
                        inputRawMin = inputCaps[inputIndex].LogicalMin;
                        inputRawMax = inputCaps[inputIndex].LogicalMax;
                        if (inputRawMax <= inputRawMin)
                        {
                            inputRawMin = 0;
                            inputRawMax = 60000;
                        }

                        featureReportId = featureCaps[featureIndex].ReportID;
                        featureUsagePage = featureCaps[featureIndex].UsagePage;
                        featureUsage = featureCaps[featureIndex].Caps.NotRange.Usage;
                        featureRawMin = featureCaps[featureIndex].LogicalMin;
                        featureRawMax = featureCaps[featureIndex].LogicalMax;
                        if (featureRawMax <= featureRawMin)
                        {
                            featureRawMin = 0;
                            featureRawMax = 60000;
                        }
                        return;
                    }
                    catch (Exception ex)
                    {
                        lastCandidateError = ex;
                        CleanupState();
                        continue;
                    }
                }
            }

            if (lastCandidateError != null)
            {
                throw new InvalidOperationException("Apple Studio Display HID brightness candidates were found, but none exposed the expected brightness reports. Last candidate error: " + lastCandidateError.Message, lastCandidateError);
            }

            throw new InvalidOperationException("Apple Studio Display HID brightness interface was not found. Supported product IDs include PID_1114 and PID_1116.");
        }
        finally
        {
            SetupDiDestroyDeviceInfoList(infoSet);
        }
    }

    public static uint GetBrightnessRaw()
    {
        EnsureInitialized();
        byte[] buffer = new byte[Math.Max(100, (int)inputReportLength)];
        buffer[0] = inputReportId;

        if (!HidD_GetInputReport(deviceHandle, buffer, buffer.Length))
        {
            throw new Win32Exception(Marshal.GetLastWin32Error(), "HidD_GetInputReport failed.");
        }

        uint value;
        int status = HidP_GetUsageValue(HIDP_REPORT_TYPE.HidP_Input, inputUsagePage, 0, inputUsage, out value, preparsedData, buffer, inputReportLength);
        if (status != HIDP_STATUS_SUCCESS)
        {
            throw new InvalidOperationException("HidP_GetUsageValue failed.");
        }

        return value;
    }

    public static void SetBrightnessRaw(uint rawValue)
    {
        EnsureInitialized();
        byte[] buffer = new byte[Math.Max(100, (int)featureReportLength)];
        buffer[0] = featureReportId;

        if (!HidD_GetFeature(deviceHandle, buffer, buffer.Length))
        {
            throw new Win32Exception(Marshal.GetLastWin32Error(), "HidD_GetFeature failed.");
        }

        int status = HidP_SetUsageValue(HIDP_REPORT_TYPE.HidP_Feature, featureUsagePage, 0, featureUsage, rawValue, preparsedData, buffer, featureReportLength);
        if (status != HIDP_STATUS_SUCCESS)
        {
            throw new InvalidOperationException("HidP_SetUsageValue failed.");
        }

        if (!HidD_SetFeature(deviceHandle, buffer, featureReportLength))
        {
            throw new Win32Exception(Marshal.GetLastWin32Error(), "HidD_SetFeature failed.");
        }
    }

    public static int GetBrightnessPercent()
    {
        uint raw = GetBrightnessRaw();
        double percent = (((double)raw - inputRawMin) / (inputRawMax - inputRawMin)) * 100.0;
        int rounded = (int)Math.Round(percent, MidpointRounding.AwayFromZero);
        if (rounded < 0) rounded = 0;
        if (rounded > 100) rounded = 100;
        return rounded;
    }

    public static void SetBrightnessPercent(int percent)
    {
        if (percent < 0) percent = 0;
        if (percent > 100) percent = 100;

        uint raw = (uint)Math.Round(featureRawMin + ((percent / 100.0) * (featureRawMax - featureRawMin)), MidpointRounding.AwayFromZero);
        SetBrightnessRaw(raw);
    }
}
"@

    Add-Type -TypeDefinition $hidTypeDefinition
}

function Get-StudioDisplayBrightnessPercent {
    Invoke-StudioDisplayHidOperation -Operation {
        [StudioDisplayHid]::GetBrightnessPercent()
    }
}

function Set-StudioDisplayBrightnessPercent {
    param([int]$Percent)
    Invoke-StudioDisplayHidOperation -Operation {
        [StudioDisplayHid]::SetBrightnessPercent($Percent)
    }
}

# Closes the display's interface after every use, because an open one can keep Windows from restarting the USB devices.
function Invoke-StudioDisplayHidOperation {
    param([Parameter(Mandatory = $true)][scriptblock]$Operation)

    try {
        try { & $Operation }
        catch {
            $firstError = $_.Exception.Message
            [StudioDisplayHid]::Reset()
            try { & $Operation }
            catch { throw "Studio Display HID operation failed after reconnect attempt. Initial error: $firstError. Retry error: $($_.Exception.Message)" }
        }
    }
    finally { [StudioDisplayHid]::Reset() }
}

function Initialize-StudioDisplayHdrSdrNative {
    if ("StudioDisplayHdrSdrNative" -as [type]) {
        return
    }

    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Microsoft.Win32;

public static class StudioDisplayHdrSdrNative
{
    private const uint AllPaths = 1;
    private const uint ActivePaths = 2;
    private const uint PathActive = 1;
    private const uint UseSuppliedDisplayConfig = 0x20;
    private const uint ValidateDisplayConfig = 0x40;
    private const uint ApplyDisplayConfig = 0x80;
    private const uint AllowDisplayConfigModeChanges = 0x400;
    private const uint InvalidModeIndex = uint.MaxValue;
    private const uint IdentityRotation = 1;
    private const uint PreferredScaling = 128;
    private const uint ForcedAvailability = 0x1C; // DISPLAYCONFIG_TARGET_FORCED_AVAILABILITY_*
    private const uint GetSourceName = 1;
    private const uint GetTargetName = 2;
    private const uint GetSdrWhiteLevel = 11;
    private const uint GetAdvancedColorInfo2 = 15;
    // Windows has a public getter but no documented setter for SDR reference white.
    private const uint SetSdrWhiteLevel = 0xFFFFFFEE;
    private const uint ActiveHdrMode = 2;
    private const int Busy = 170;
    private const int DeviceNotConnected = 1167;
    private const int Retry = 1237;
    private const int InsufficientBuffer = 122;
    private const uint MinRawLevel = 1000; // 80 nits
    private const uint RawPerPercent = 50; // 4 nits per Windows slider point
    private const ushort XdrManufacturer = 0x1006;
    private const ushort XdrProduct = 0xAE3A;
    private const string WriteMutexName = "StudioDisplayHdrSdrWhiteWrite";
    private const string XdrUsbId = @"USB\VID_05AC&PID_1116";
    private const uint PresentUsbEnumerator = 0x101; // CM_GETIDLIST_FILTER_PRESENT | FILTER_ENUMERATOR
    private const uint ConfigBufferSmall = 0x1A;

    [DllImport("user32.dll")]
    private static extern int GetDisplayConfigBufferSizes(uint flags, out uint pathCount, out uint modeCount);

    [DllImport("user32.dll")]
    private static extern int QueryDisplayConfig(
        uint flags, ref uint pathCount, [Out] DisplayPath[] paths,
        ref uint modeCount, [Out] DisplayMode[] modes, IntPtr topology);

    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern int SetDisplayConfig(
        uint pathCount, [In] DisplayPath[] paths, uint modeCount, IntPtr modes, uint flags);

    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern int DisplayConfigGetDeviceInfo(ref TargetName packet);

    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern int DisplayConfigGetDeviceInfo(ref SourceName packet);

    [DllImport("cfgmgr32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint CM_Get_Device_ID_List_SizeW(out uint length, string filter, uint flags);

    [DllImport("cfgmgr32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint CM_Get_Device_ID_ListW(string filter, [Out] char[] buffer, uint length, uint flags);

    [DllImport("setupapi.dll", SetLastError = true)]
    private static extern IntPtr SetupDiCreateDeviceInfoList(IntPtr classGuid, IntPtr parent);

    [DllImport("setupapi.dll", ExactSpelling = true, CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool SetupDiOpenDeviceInterfaceW(IntPtr devices, string devicePath,
        uint openFlags, ref MonitorDeviceInterface deviceInterface);

    [DllImport("setupapi.dll", ExactSpelling = true, CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool SetupDiGetDeviceInterfaceDetailW(IntPtr devices, ref MonitorDeviceInterface deviceInterface,
        IntPtr detail, uint detailSize, out uint requiredSize, ref MonitorDeviceInfo deviceInfo);

    [DllImport("setupapi.dll", ExactSpelling = true, CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool SetupDiGetDeviceInstanceIdW(IntPtr devices, ref MonitorDeviceInfo deviceInfo,
        StringBuilder instanceId, uint instanceIdSize, out uint requiredSize);

    [DllImport("setupapi.dll")]
    private static extern bool SetupDiDestroyDeviceInfoList(IntPtr devices);

    [DllImport("user32.dll")]
    private static extern int DisplayConfigGetDeviceInfo(ref AdvancedColorInfo packet);

    [DllImport("user32.dll")]
    private static extern int DisplayConfigGetDeviceInfo(ref SdrWhiteLevel packet);

    [DllImport("user32.dll")]
    private static extern int DisplayConfigSetDeviceInfo(ref SdrWhiteLevelWrite packet);

    [DllImport("powrprof.dll", ExactSpelling = true)]
    private static extern uint PowerGetActiveScheme(IntPtr userRoot, out IntPtr activePlan);

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern IntPtr LocalFree(IntPtr memory);

    [DllImport("user32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern bool EnumDisplaySettingsW(string deviceName, uint modeIndex, ref GdiMode mode);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int ChangeDisplaySettingsExW(string deviceName, ref GdiMode mode, IntPtr window, uint flags, IntPtr parameter);

    [DllImport("user32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern IntPtr FindWindowW(string className, string title);

    [DllImport("user32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint RegisterWindowMessageW(string name);

    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern bool PostMessageW(IntPtr window, uint message, IntPtr first, IntPtr second);

    // DEVMODEW, reduced to the fields that are used here.
    [StructLayout(LayoutKind.Explicit, Size = 220)]
    private struct GdiMode
    {
        [FieldOffset(68)]
        public ushort Size;
        [FieldOffset(72)]
        public uint Fields;
        [FieldOffset(172)]
        public int Width;
        [FieldOffset(176)]
        public int Height;
        [FieldOffset(184)]
        public int RefreshRate;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorDeviceInterface
    {
        public uint Size;
        public Guid InterfaceClass;
        public uint Flags;
        public IntPtr Reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorDeviceInfo
    {
        public uint Size;
        public Guid DeviceClass;
        public uint DeviceInstance;
        public IntPtr Reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Luid
    {
        public uint LowPart;
        public int HighPart;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Target
    {
        public Luid Adapter;
        public uint Id;
    }

    // DISPLAYCONFIG_PATH_INFO's 20-byte source precedes its target info.
    [StructLayout(LayoutKind.Explicit, Size = 72)]
    private struct DisplayPath
    {
        [FieldOffset(0)]
        public Target Source;
        [FieldOffset(12)]
        public uint SourceModeIndex;
        [FieldOffset(20)]
        public Target Target;
        [FieldOffset(32)]
        public uint TargetModeIndex;
        [FieldOffset(36)]
        public int OutputTechnology;
        [FieldOffset(40)]
        public uint Rotation;
        [FieldOffset(44)]
        public uint Scaling;
        [FieldOffset(60)]
        public uint TargetAvailable;
        [FieldOffset(64)]
        public uint TargetStatus;
        [FieldOffset(68)]
        public uint Flags;
    }

    // QueryDisplayConfig also requires mode buffers. The brightness route does not use them.
    [StructLayout(LayoutKind.Explicit, Size = 64)]
    private struct DisplayMode
    {
        [FieldOffset(0)]
        public uint InfoType;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DeviceInfoHeader
    {
        public uint Type;
        public uint Size;
        public Luid Adapter;
        public uint Id;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct SourceName
    {
        public DeviceInfoHeader Header;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string GdiDeviceName;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct TargetName
    {
        public DeviceInfoHeader Header;
        public uint Flags;
        public int OutputTechnology;
        public ushort EdidManufacturer;
        public ushort EdidProduct;
        public uint ConnectorInstance;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)]
        public string FriendlyName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string DevicePath;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct AdvancedColorInfo
    {
        public DeviceInfoHeader Header;
        public uint Flags;
        public uint ColorEncoding;
        public uint BitsPerChannel;
        public uint ActiveMode;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SdrWhiteLevel
    {
        public DeviceInfoHeader Header;
        public uint Value;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SdrWhiteLevelWrite
    {
        public DeviceInfoHeader Header;
        public uint Value;
        public byte FinalValue;
    }

    public sealed class Brightness
    {
        public int Percent { get; private set; }
        public uint RawLevel { get; private set; }
        public string AdapterId { get; private set; }
        public uint TargetId { get; private set; }

        internal Brightness(int percent, uint rawLevel, string adapterId, uint targetId)
        {
            Percent = percent;
            RawLevel = rawLevel;
            AdapterId = adapterId;
            TargetId = targetId;
        }
    }

    public sealed class ConnectionSnapshot
    {
        public bool Known { get; internal set; }
        public bool StudioActive { get; internal set; }
        public bool StudioAvailable { get; internal set; }
        public bool InternalActive { get; internal set; }
        public bool ExternalOnly { get; internal set; }
        public bool CanSwitch { get; internal set; }
        public bool? UsbPresent { get; internal set; }
        public int AvailableInternalTargetCount { get; internal set; }
        public string InternalTargetKey { get; internal set; }
        public bool ExtendedToInternal { get; internal set; }
        public int ActiveAvailableTargetCount { get; internal set; }
        public string StudioTargetKey { get; internal set; }
        public string StudioSourceName { get; internal set; }
        public string StudioMonitorDevicePath { get; internal set; }
        public string Signature { get; internal set; }
        public int CcdStatus { get; internal set; }
        public uint UsbStatus { get; internal set; }
    }

    private sealed class AvailableTarget
    {
        public bool IsStudio;
        public bool IsInternal;
        public bool IsActive;
        public Target Source;
        public List<DisplayPath> CandidatePaths;
        public string MonitorDevicePath;
    }

    public sealed class DisplayModes
    {
        public int Width { get; internal set; }
        public int Height { get; internal set; }
        public int RefreshRate { get; internal set; }
        public int[] FiveKRefreshRates { get; internal set; }
    }

    // Returns the current mode and the 5120x2880 entries of the Windows mode table, or null for an unknown device.
    public static DisplayModes GetDisplayModes(string deviceName)
    {
        GdiMode mode = new GdiMode { Size = (ushort)Marshal.SizeOf(typeof(GdiMode)) };
        if (string.IsNullOrEmpty(deviceName) || !EnumDisplaySettingsW(deviceName, uint.MaxValue, ref mode)) return null;

        DisplayModes modes = new DisplayModes { Width = mode.Width, Height = mode.Height, RefreshRate = mode.RefreshRate };
        List<int> rates = new List<int>();
        for (uint index = 0; EnumDisplaySettingsW(deviceName, index, ref mode); index++)
        {
            if (mode.Width == 5120 && mode.Height == 2880 && !rates.Contains(mode.RefreshRate)) rates.Add(mode.RefreshRate);
        }
        rates.Sort();
        modes.FiveKRefreshRates = rates.ToArray();
        return modes;
    }

    // Asks whether the display would accept a mode and does not switch to it.
    public static bool AcceptsDisplayMode(string deviceName, int width, int height, int refreshRate)
    {
        GdiMode mode = new GdiMode { Size = (ushort)Marshal.SizeOf(typeof(GdiMode)) };
        if (string.IsNullOrEmpty(deviceName) || !EnumDisplaySettingsW(deviceName, uint.MaxValue, ref mode)) return false;
        mode.Width = width;
        mode.Height = height;
        mode.RefreshRate = refreshRate;
        mode.Fields = 0x00080000 | 0x00100000 | 0x00400000; // width, height and refresh rate
        return ChangeDisplaySettingsExW(deviceName, ref mode, IntPtr.Zero, 2, IntPtr.Zero) == 0; // 2 is CDS_TEST
    }

    private static DeviceInfoHeader NewHeader(uint type, int size, Target target)
    {
        return new DeviceInfoHeader {
            Type = type, Size = (uint)size, Adapter = target.Adapter, Id = target.Id
        };
    }

    private static string TargetKey(Target target)
    {
        return string.Format(System.Globalization.CultureInfo.InvariantCulture,
            "{0:X8}:{1:X8}:{2}", target.Adapter.HighPart, target.Adapter.LowPart, target.Id);
    }

    private static bool IsInternalOutput(int technology)
    {
        // LVDS, embedded DisplayPort, embedded UDI and the generic internal flag.
        return technology == 6 || technology == 11 || technology == 13 || technology == int.MinValue;
    }

    private static bool? ReadXdrUsbPresence(out uint result)
    {
        result = ConfigBufferSmall;
        for (int attempt = 0; attempt < 3; attempt++)
        {
            uint length;
            result = CM_Get_Device_ID_List_SizeW(out length, "USB", PresentUsbEnumerator);
            if (result != 0) return null;
            if (length <= 1) return false;
            char[] buffer = new char[length];
            result = CM_Get_Device_ID_ListW("USB", buffer, length, PresentUsbEnumerator);
            if (result == ConfigBufferSmall) continue;
            if (result != 0) return null;

            // The API returns MULTI_SZ, including embedded NULs separating device IDs.
            int start = 0;
            while (start < buffer.Length && buffer[start] != '\0')
            {
                int end = Array.IndexOf(buffer, '\0', start);
                if (end < 0) break;
                int suffix = start + XdrUsbId.Length;
                if (end > suffix && (buffer[suffix] == '\\' || buffer[suffix] == '&') &&
                    string.Compare(new string(buffer, start, XdrUsbId.Length), XdrUsbId,
                        StringComparison.OrdinalIgnoreCase) == 0)
                {
                    return true;
                }
                start = end + 1;
            }
            return false;
        }
        return null;
    }

    private static DisplayPath[] QueryPaths(uint flags, out uint pathCount, out int result)
    {
        pathCount = 0;
        result = InsufficientBuffer;
        for (int attempt = 0; attempt < 3; attempt++)
        {
            uint modeCount;
            result = GetDisplayConfigBufferSizes(flags, out pathCount, out modeCount);
            if (result != 0) return null;
            if (pathCount == 0) return new DisplayPath[0];
            DisplayPath[] paths = new DisplayPath[pathCount];
            DisplayMode[] modes = new DisplayMode[Math.Max(1u, modeCount)];
            result = QueryDisplayConfig(flags, ref pathCount, paths, ref modeCount, modes, IntPtr.Zero);
            if (result != InsufficientBuffer) return result == 0 ? paths : null;
        }
        return null;
    }

    public static ConnectionSnapshot GetConnection()
    {
        Dictionary<string, AvailableTarget> targets;
        ConnectionSnapshot snapshot = ReadConnection(out targets);
        uint usbResult;
        snapshot.UsbPresent = ReadXdrUsbPresence(out usbResult);
        snapshot.UsbStatus = usbResult;
        return snapshot;
    }

    public static string ResolveMonitorInstanceId(string devicePath)
    {
        IntPtr devices = SetupDiCreateDeviceInfoList(IntPtr.Zero, IntPtr.Zero);
        if (devices == new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
        try
        {
            MonitorDeviceInterface deviceInterface = new MonitorDeviceInterface {
                Size = (uint)Marshal.SizeOf(typeof(MonitorDeviceInterface))
            };
            if (!SetupDiOpenDeviceInterfaceW(devices, devicePath, 0, ref deviceInterface))
                throw new Win32Exception(Marshal.GetLastWin32Error());

            MonitorDeviceInfo deviceInfo = new MonitorDeviceInfo {
                Size = (uint)Marshal.SizeOf(typeof(MonitorDeviceInfo))
            };
            // SetupAPI fills the devnode information in a size-only interface-detail query.
            uint required;
            if (!SetupDiGetDeviceInterfaceDetailW(devices, ref deviceInterface, IntPtr.Zero, 0, out required, ref deviceInfo))
            {
                int error = Marshal.GetLastWin32Error();
                if (error != InsufficientBuffer) throw new Win32Exception(error);
            }

            StringBuilder instanceId = new StringBuilder(256);
            if (!SetupDiGetDeviceInstanceIdW(devices, ref deviceInfo, instanceId, (uint)instanceId.Capacity, out required))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            return instanceId.ToString();
        }
        finally { SetupDiDestroyDeviceInfoList(devices); }
    }

    private static ConnectionSnapshot ReadConnection(out Dictionary<string, AvailableTarget> targets)
    {
        ConnectionSnapshot snapshot = new ConnectionSnapshot();
        targets = new Dictionary<string, AvailableTarget>(StringComparer.Ordinal);
        int result;
        uint pathCount;
        DisplayPath[] paths = QueryPaths(AllPaths, out pathCount, out result);
        snapshot.CcdStatus = result;
        if (paths == null) return snapshot;

        for (int index = 0; index < pathCount; index++)
        {
            DisplayPath path = paths[index];
            // Removal is asynchronous. A path may still be active after availability drops.
            // Ignore force-projected targets, which do not establish physical presence.
            if (path.TargetAvailable == 0 || (path.TargetStatus & ForcedAvailability) != 0) continue;
            string key = TargetKey(path.Target);
            AvailableTarget target;
            if (!targets.TryGetValue(key, out target))
            {
                TargetName name = new TargetName {
                    Header = NewHeader(GetTargetName, Marshal.SizeOf(typeof(TargetName)), path.Target)
                };
                result = DisplayConfigGetDeviceInfo(ref name);
                if (result != 0)
                {
                    snapshot.CcdStatus = result;
                    return snapshot;
                }
                target = new AvailableTarget {
                    IsStudio = IsStudioDisplayXdr(name),
                    IsInternal = IsInternalOutput(name.OutputTechnology) || IsInternalOutput(path.OutputTechnology),
                    MonitorDevicePath = name.DevicePath
                };
                if (target.IsStudio || target.IsInternal) target.CandidatePaths = new List<DisplayPath>();
                targets.Add(key, target);
            }
            if (target.CandidatePaths != null) target.CandidatePaths.Add(path);
            if ((path.Flags & PathActive) != 0)
            {
                target.IsActive = true;
                target.Source = path.Source;
            }
        }

        int studioTargets = 0;
        int nonStudioExternalTargets = 0;
        AvailableTarget uniqueStudio = null;
        List<string> signature = new List<string>();
        foreach (KeyValuePair<string, AvailableTarget> item in targets)
        {
            AvailableTarget target = item.Value;
            if (target.IsStudio)
            {
                studioTargets++;
                snapshot.StudioAvailable = true;
                snapshot.StudioActive |= target.IsActive;
                snapshot.StudioTargetKey = item.Key;
                uniqueStudio = target;
                signature.Add("XDR=" + item.Key + (target.IsActive ? ":active" : ":available"));
            }
            else
            {
                if (!target.IsInternal)
                {
                    nonStudioExternalTargets++;
                    signature.Add("external=" + item.Key + (target.IsActive ? ":active" : ":available"));
                }
                else
                {
                    snapshot.AvailableInternalTargetCount++;
                    snapshot.InternalTargetKey = item.Key;
                    if (target.IsActive) signature.Add("internal=" + item.Key);
                }
            }
            if (target.IsActive)
            {
                snapshot.ActiveAvailableTargetCount++;
                snapshot.InternalActive |= target.IsInternal;
            }
        }
        snapshot.Known = true;
        snapshot.ExternalOnly = studioTargets == 1 && snapshot.StudioActive && snapshot.ActiveAvailableTargetCount == 1;
        snapshot.CanSwitch = studioTargets == 1 && nonStudioExternalTargets == 0;
        if (studioTargets != 1) snapshot.StudioTargetKey = null;
        if (snapshot.AvailableInternalTargetCount != 1) snapshot.InternalTargetKey = null;
        if (studioTargets == 1) snapshot.StudioMonitorDevicePath = uniqueStudio.MonitorDevicePath;
        if (studioTargets == 1 && uniqueStudio.IsActive)
        {
            if (snapshot.InternalTargetKey != null && snapshot.ActiveAvailableTargetCount == 2)
            {
                AvailableTarget panel = targets[snapshot.InternalTargetKey];
                snapshot.ExtendedToInternal = panel.IsActive && !panel.Source.Equals(uniqueStudio.Source);
            }
            SourceName source = new SourceName {
                Header = NewHeader(GetSourceName, Marshal.SizeOf(typeof(SourceName)), uniqueStudio.Source)
            };
            if (DisplayConfigGetDeviceInfo(ref source) == 0) snapshot.StudioSourceName = source.GdiDeviceName;
        }
        signature.Sort(StringComparer.Ordinal);
        snapshot.Signature = signature.Count == 0 ? "no-available-active-display" : string.Join("|", signature.ToArray());
        return snapshot;
    }

    private static int CheckExternalTarget(ConnectionSnapshot snapshot, string expectedKey)
    {
        if (!snapshot.Known) return snapshot.CcdStatus;
        if (!string.Equals(snapshot.StudioTargetKey, expectedKey, StringComparison.Ordinal))
            return DeviceNotConnected;
        return snapshot.CanSwitch ? 0 : Busy;
    }

    private static DisplayPath PathWithPreferredModes(DisplayPath candidate)
    {
        // Supply only this path and let Windows select its modes. Zero refresh and
        // scan-line ordering request the most suitable refresh rate.
        return new DisplayPath {
            Source = candidate.Source,
            SourceModeIndex = InvalidModeIndex,
            Target = candidate.Target,
            TargetModeIndex = InvalidModeIndex,
            OutputTechnology = candidate.OutputTechnology,
            Rotation = (candidate.Flags & PathActive) != 0 ? candidate.Rotation : IdentityRotation,
            Scaling = PreferredScaling,
            TargetAvailable = candidate.TargetAvailable,
            Flags = PathActive
        };
    }

    private static int ConfigureExternalPath(DisplayPath candidate, uint operation)
    {
        return SetDisplayConfig(1, new DisplayPath[] { PathWithPreferredModes(candidate) }, 0, IntPtr.Zero,
            UseSuppliedDisplayConfig | AllowDisplayConfigModeChanges | operation);
    }

    public static int SetExternalOnlyByTarget(string expectedKey, bool validateOnly)
    {
        return SetExternalOnlyByTarget(expectedKey, validateOnly, false);
    }

    public static int SetExternalOnlyByTarget(string expectedKey, bool validateOnly, bool forceApply)
    {
        if (string.IsNullOrEmpty(expectedKey)) return DeviceNotConnected;
        Dictionary<string, AvailableTarget> targets;
        ConnectionSnapshot snapshot = ReadConnection(out targets);
        int result = CheckExternalTarget(snapshot, expectedKey);
        if (result != 0 || (!validateOnly && snapshot.ExternalOnly)) return result;

        // QueryDisplayConfig orders active paths first, followed by inactive alternatives.
        foreach (DisplayPath candidate in targets[expectedKey].CandidatePaths)
        {
            result = ConfigureExternalPath(candidate, ValidateDisplayConfig);
            if (result != 0) continue;
            if (validateOnly) return 0;

            // The cable, active desktop, and competing targets can change during validation.
            snapshot = ReadConnection(out targets);
            result = CheckExternalTarget(snapshot, expectedKey);
            if (result != 0 || snapshot.ExternalOnly) return result;
            foreach (DisplayPath current in targets[expectedKey].CandidatePaths)
            {
                if (current.Source.Equals(candidate.Source))
                    // If a hybrid GPU keeps restoring clone mode after an accepted request,
                    // force the driver to apply this same scoped path (SDC_NO_OPTIMIZATION).
                    return ConfigureExternalPath(current, ApplyDisplayConfig | (forceApply ? 0x100u : 0u));
            }
            return Retry;
        }
        return result;
    }

    public static int SetXdrExtendedByTargets(string xdrKey, string internalKey, bool validateOnly)
    {
        if (string.IsNullOrEmpty(xdrKey) || string.IsNullOrEmpty(internalKey)) return DeviceNotConnected;
        Dictionary<string, AvailableTarget> targets;
        ConnectionSnapshot snapshot = ReadConnection(out targets);
        int result = CheckExternalTarget(snapshot, xdrKey);
        if (result != 0) return result;
        if (!snapshot.ExternalOnly || snapshot.InternalTargetKey != internalKey) return Busy;

        // Keep the desktop source of the active external display. A different source
        // for the panel creates an extended desktop; a shared source would clone it.
        DisplayPath xdrPath = targets[xdrKey].CandidatePaths.Find(p => (p.Flags & PathActive) != 0);
        if ((xdrPath.Flags & PathActive) == 0) return Retry;
        int lastError = DeviceNotConnected;
        foreach (DisplayPath panelPath in targets[internalKey].CandidatePaths)
        {
            if (panelPath.Source.Equals(xdrPath.Source)) continue;
            DisplayPath[] desired = { PathWithPreferredModes(xdrPath), PathWithPreferredModes(panelPath) };
            lastError = SetDisplayConfig(2, desired, 0, IntPtr.Zero,
                UseSuppliedDisplayConfig | AllowDisplayConfigModeChanges | ValidateDisplayConfig);
            if (lastError != 0) continue;
            if (validateOnly) return 0;

            Dictionary<string, AvailableTarget> current;
            snapshot = ReadConnection(out current);
            result = CheckExternalTarget(snapshot, xdrKey);
            if (result != 0) return result;
            if (!snapshot.ExternalOnly || snapshot.InternalTargetKey != internalKey ||
                !current[xdrKey].Source.Equals(xdrPath.Source) ||
                !current[internalKey].CandidatePaths.Exists(p => p.Source.Equals(panelPath.Source))) return Retry;
            return SetDisplayConfig(2, desired, 0, IntPtr.Zero,
                UseSuppliedDisplayConfig | AllowDisplayConfigModeChanges | ApplyDisplayConfig);
        }
        return lastError;
    }

    private static void RequireSuccess(int result, string operation)
    {
        if (result != 0)
        {
            throw new Win32Exception(result, string.Format("{0} failed (Win32 {1}).", operation, result));
        }
    }

    private static bool HasXdrOverride(string instance)
    {
        // The manager's Boot Camp-style monitor INF can expose this panel as MS_0001.
        // Confirm that exact instance still has the APPAE3A base EDID before targeting it.
        if (string.IsNullOrEmpty(instance) || instance.IndexOf('\\') >= 0)
        {
            return false;
        }

        string keyPath = @"SYSTEM\CurrentControlSet\Enum\DISPLAY\MS_0001\" + instance + @"\Device Parameters\EDID_OVERRIDE";
        using (RegistryKey key = Registry.LocalMachine.OpenSubKey(keyPath))
        {
            byte[] edid = key == null ? null : key.GetValue("0") as byte[];
            if (edid == null || edid.Length != 128 ||
                edid[0] != 0 || edid[7] != 0 ||
                edid[8] != 0x06 || edid[9] != 0x10 ||
                edid[10] != 0x3A || edid[11] != 0xAE)
            {
                return false;
            }

            int sum = 0;
            for (int index = 0; index < edid.Length; index++)
            {
                if (index >= 1 && index <= 6 && edid[index] != 0xFF)
                {
                    return false;
                }
                sum += edid[index];
            }
            return (sum & 0xFF) == 0;
        }
    }

    private static bool IsStudioDisplayXdr(TargetName name)
    {
        string[] pathParts = (name.DevicePath ?? "").Split('#');
        if (pathParts.Length < 3 || !string.Equals(pathParts[0], @"\\?\DISPLAY", StringComparison.OrdinalIgnoreCase))
        {
            return false;
        }

        if (string.Equals(pathParts[1], "APPAE3A", StringComparison.OrdinalIgnoreCase))
        {
            return true;
        }

        if (!string.Equals(pathParts[1], "MS_0001", StringComparison.OrdinalIgnoreCase))
        {
            return false;
        }

        bool edidIdsValid = (name.Flags & 4) != 0;
        return (edidIdsValid && name.EdidManufacturer == XdrManufacturer && name.EdidProduct == XdrProduct)
            || HasXdrOverride(pathParts[2]);
    }

    private static bool IsHdrActive(Target target)
    {
        AdvancedColorInfo color = new AdvancedColorInfo {
            Header = NewHeader(GetAdvancedColorInfo2, Marshal.SizeOf(typeof(AdvancedColorInfo)), target)
        };
        RequireSuccess(DisplayConfigGetDeviceInfo(ref color), "Reading Studio Display XDR active color mode");
        return color.ActiveMode == ActiveHdrMode;
    }

    private static Target? FindHdrTarget()
    {
        for (int attempt = 0; attempt < 3; attempt++)
        {
            uint pathCount, modeCount;
            RequireSuccess(GetDisplayConfigBufferSizes(ActivePaths, out pathCount, out modeCount), "Enumerating active displays");
            if (pathCount == 0)
            {
                return null;
            }

            DisplayPath[] paths = new DisplayPath[pathCount];
            DisplayMode[] modes = new DisplayMode[Math.Max(1u, modeCount)];
            int result = QueryDisplayConfig(ActivePaths, ref pathCount, paths, ref modeCount, modes, IntPtr.Zero);
            if (result == InsufficientBuffer)
            {
                continue;
            }
            RequireSuccess(result, "Querying active displays");

            Target? selected = null;
            for (int index = 0; index < pathCount; index++)
            {
                Target target = paths[index].Target;
                TargetName name = new TargetName {
                    Header = NewHeader(GetTargetName, Marshal.SizeOf(typeof(TargetName)), target)
                };
                RequireSuccess(DisplayConfigGetDeviceInfo(ref name), "Reading an active display identity");
                if (!IsStudioDisplayXdr(name) || !IsHdrActive(target))
                {
                    continue;
                }

                if (selected.HasValue)
                {
                    throw new InvalidOperationException("More than one Studio Display XDR has HDR active. Brightness was not changed.");
                }
                selected = target;
            }
            return selected;
        }
        throw new InvalidOperationException("Display topology changed while locating Studio Display XDR. Brightness was not changed.");
    }

    private static uint ReadRaw(Target target)
    {
        SdrWhiteLevel packet = new SdrWhiteLevel {
            Header = NewHeader(GetSdrWhiteLevel, Marshal.SizeOf(typeof(SdrWhiteLevel)), target)
        };
        RequireSuccess(DisplayConfigGetDeviceInfo(ref packet), "Reading Studio Display XDR SDR content brightness");
        return packet.Value;
    }

    public static Brightness GetBrightness()
    {
        Target? selected = FindHdrTarget();
        if (!selected.HasValue)
        {
            return null;
        }

        Target target = selected.Value;
        uint raw = ReadRaw(target);
        int percent = (int)Math.Round(((double)raw - MinRawLevel) / RawPerPercent, MidpointRounding.AwayFromZero);
        string adapterId = string.Format("{0:X8}:{1:X8}", target.Adapter.HighPart, target.Adapter.LowPart);
        return new Brightness(Math.Max(0, Math.Min(100, percent)), raw, adapterId, target.Id);
    }

    public static void SetBrightness(int percent)
    {
        // The screenshot guard takes the same lock across its compare and restore.
        using (Mutex writeMutex = new Mutex(false, WriteMutexName))
        {
            bool ownsMutex = false;
            try
            {
                try { ownsMutex = writeMutex.WaitOne(2000); }
                catch (AbandonedMutexException) { ownsMutex = true; }
                if (!ownsMutex)
                {
                    throw new TimeoutException("Another Studio Display operation is changing SDR content brightness.");
                }

                Target? selected = FindHdrTarget();
                if (!selected.HasValue || !IsHdrActive(selected.Value))
                {
                    throw new InvalidOperationException("No Studio Display XDR currently has HDR active.");
                }

                Target target = selected.Value;
                uint level = MinRawLevel + (uint)Math.Max(0, Math.Min(100, percent)) * RawPerPercent;
                SdrWhiteLevelWrite packet = new SdrWhiteLevelWrite {
                    Header = NewHeader(SetSdrWhiteLevel, Marshal.SizeOf(typeof(SdrWhiteLevelWrite)), target),
                    Value = level,
                    FinalValue = 1
                };
                RequireSuccess(DisplayConfigSetDeviceInfo(ref packet), "Changing Studio Display XDR SDR content brightness");
                uint actualLevel = ReadRaw(target);
                if (actualLevel != level)
                {
                    throw new InvalidOperationException(string.Format(
                        "Windows reported SDR white level {0} after setting {1}.", actualLevel, level));
                }
            }
            finally
            {
                if (ownsMutex) writeMutex.ReleaseMutex();
            }
        }
    }

    // Posts a message of this name to the window with the same title and does not wait for it. Returns false if there
    // is no such window.
    public static bool PostNotice(string name, int first, int second)
    {
        IntPtr window = FindWindowW(null, name);
        return window != IntPtr.Zero && PostMessageW(window, RegisterWindowMessageW(name), new IntPtr(first), new IntPtr(second));
    }

    public static string GetActivePowerPlan()
    {
        IntPtr plan;
        RequireSuccess((int)PowerGetActiveScheme(IntPtr.Zero, out plan), "Reading the active power plan");
        try { return ((Guid)Marshal.PtrToStructure(plan, typeof(Guid))).ToString(); }
        finally { LocalFree(plan); }
    }
}
'@
}

function Get-StudioDisplayHdrSdrBrightness {
    Initialize-StudioDisplayHdrSdrNative
    [StudioDisplayHdrSdrNative]::GetBrightness()
}

function Get-StudioDisplayConnectionSnapshot {
    Initialize-StudioDisplayHdrSdrNative
    [StudioDisplayHdrSdrNative]::GetConnection()
}

function Resolve-StudioDisplayMonitorInstanceId {
    param([Parameter(Mandatory = $true)][string]$DevicePath)

    Initialize-StudioDisplayHdrSdrNative
    [StudioDisplayHdrSdrNative]::ResolveMonitorInstanceId($DevicePath)
}

function Get-StudioDisplayScopedXdrConnection {
    param([string]$ExpectedAdapter, [string]$ExpectedTargetKey, [string]$ExpectedMonitorDevicePath)

    $connection = Get-StudioDisplayConnectionSnapshot
    if (-not ($connection.Known -and $connection.ExternalOnly -and $connection.CanSwitch -and
              $connection.StudioTargetKey -and $connection.StudioMonitorDevicePath -and $connection.StudioSourceName)) {
        return
    }
    if ($ExpectedAdapter -and ($connection.StudioTargetKey -replace ':\d+$', '') -ne $ExpectedAdapter) { return }
    if ($ExpectedTargetKey -and $connection.StudioTargetKey -ne $ExpectedTargetKey) { return }
    if ($ExpectedMonitorDevicePath -and $connection.StudioMonitorDevicePath -ne $ExpectedMonitorDevicePath) { return }
    $connection
}

function Get-StudioDisplayPresentXdrMonitorInstance {
    param([Parameter(Mandatory = $true)][string]$DevicePath)

    $instance = Resolve-StudioDisplayMonitorInstanceId -DevicePath $DevicePath
    if ($instance -notmatch '^DISPLAY\\(?:APPAE3A|MS_0001)\\[\w&.-]+$') {
        throw "The verified display interface did not resolve to an XDR monitor instance."
    }
    $present = @(Get-PnpDevice -PresentOnly -InstanceId $instance -ErrorAction Stop |
        Where-Object { $_.Class -eq "Monitor" -and $_.InstanceId -eq $instance })
    if ($present.Count -ne 1) {
        throw "SetupAPI's XDR monitor instance is no longer present."
    }
    $instance
}

# Runs pnputil and returns its exit code and what it said. A device that does not answer must not keep the caller
# forever, so pnputil gets 45 seconds; the exit code is 1460 then, the timeout of Windows. EachSecond runs meanwhile
# and once more at the end.
function Invoke-StudioDisplayPnpUtil {
    param([Parameter(Mandatory = $true)][string]$Arguments, [scriptblock]$EachSecond, [int]$TimeoutSeconds = 45)

    $start = [Diagnostics.ProcessStartInfo]::new((Join-Path $env:WINDIR "System32\pnputil.exe"), $Arguments)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    # What it says must not mix into what the caller returns.
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($start)
    try {
        $texts = $process.StandardOutput.ReadToEndAsync(), $process.StandardError.ReadToEndAsync()
        $timedOut = $false
        $seconds = 0.0
        $lookedAt = Get-Date
        while (-not $process.WaitForExit(1000)) {
            if ($EachSecond) { $null = & $EachSecond }
            # It looks every second, so a long gap means that the PC has slept. The time begins again then.
            $now = Get-Date
            $step = ($now - $lookedAt).TotalSeconds
            $lookedAt = $now
            $seconds = if ([Math]::Abs($step) -gt 30) { 0.0 } else { $seconds + $step }
            if ($seconds -ge $TimeoutSeconds) {
                $timedOut = $true
                try { $process.Kill() } catch { Write-Verbose "pnputil has just ended: $($_.Exception.Message)" }
                $null = $process.WaitForExit(2000)
                break
            }
        }
        if ($EachSecond) { $null = & $EachSecond }
        [pscustomobject]@{
            ExitCode = if ($timedOut) { 1460 } else { $process.ExitCode }
            Output = @($texts | Where-Object { $_.Wait(2000) } | ForEach-Object { $_.Result -split "\r?\n" } | Where-Object { $_ })
        }
    }
    finally { $process.Dispose() }
}

function Restart-StudioDisplayXdrMonitor {
    param(
        [Parameter(Mandatory = $true)][ValidatePattern('^[0-9a-fA-F]{8}:[0-9a-fA-F]{8}:\d+$')][string]$ExpectedTargetKey,
        [Parameter(Mandatory = $true)][string]$ExpectedMonitorDevicePath,
        [scriptblock]$EachSecond
    )

    # The CCD key includes the adapter LUID and target ID. Resolve the monitor from
    # its CCD interface, then recheck both identifiers after the slower SetupAPI/PnP calls.
    $scope = @{ ExpectedTargetKey = $ExpectedTargetKey; ExpectedMonitorDevicePath = $ExpectedMonitorDevicePath }
    if (-not (Get-StudioDisplayScopedXdrConnection @scope)) {
        throw "The expected XDR monitor is no longer the only active display."
    }
    $instance = Get-StudioDisplayPresentXdrMonitorInstance -DevicePath $ExpectedMonitorDevicePath
    if (-not (Get-StudioDisplayScopedXdrConnection @scope)) {
        throw "The verified XDR display path changed just before the monitor restart."
    }
    $started = Get-Date
    $result = Invoke-StudioDisplayPnpUtil -Arguments "/restart-device `"$instance`"" -EachSecond $EachSecond
    [pscustomobject]@{
        InstanceId = $instance
        ExitCode = $result.ExitCode
        Output = $result.Output
        StartedAt = $started.ToString("o")
        FinishedAt = (Get-Date).ToString("o")
    }
}

function Get-StudioDisplayScopedXdrColor {
    param([Parameter(Mandatory = $true)]$Connection)

    $probe = Join-Path $PSScriptRoot "Get-StudioDisplayAdvancedColorState.ps1"
    $colors = @(& $probe -SkipDxDiagFallback | Where-Object {
        "$($_.TargetAdapter):$($_.TargetId)" -eq $Connection.StudioTargetKey -and
        $_.QueryApi -eq "GET_ADVANCED_COLOR_INFO_2" -and $_.QueryError -eq 0
    })
    if ($colors.Count -eq 1) { $colors[0] }
}

# The two functions below read the state of the XDR in this process, which takes a few milliseconds. Known is
# false when Windows does not tell, for example while the XDR is not lit; every other field is then false or 0.
function Get-StudioDisplayModeState {
    param([Parameter(Mandatory = $true)][AllowNull()][object]$Connection)

    $modes = $null
    $summary = "the XDR has no desktop"
    if ($Connection.StudioSourceName) {
        try { $modes = [StudioDisplayHdrSdrNative]::GetDisplayModes($Connection.StudioSourceName) }
        catch { $summary = $_.Exception.Message }
    }
    if ($modes) {
        $summary = "current mode $($modes.Width)x$($modes.Height)@$($modes.RefreshRate)Hz, 5K at $(if ($modes.FiveKRefreshRates) { $modes.FiveKRefreshRates -join '/' } else { 'no' }) Hz"
    }
    $current5K = [bool]($modes -and $modes.Width -eq 5120 -and $modes.Height -eq 2880)
    [pscustomobject]@{
        Known = [bool]$modes
        Width = if ($modes) { $modes.Width } else { 0 }
        Height = if ($modes) { $modes.Height } else { 0 }
        RefreshRate = if ($modes) { $modes.RefreshRate } else { 0 }
        HasCurrent5K = $current5K
        Current5KRefreshRate = if ($current5K) { $modes.RefreshRate } else { 0 }
        HasCurrent5K60OrHigher = [bool]($current5K -and $modes.RefreshRate -ge 59)
        Has5K60Enumerated = [bool]($modes -and $modes.FiveKRefreshRates -contains 60)
        Has5K120Enumerated = [bool]($modes -and $modes.FiveKRefreshRates -contains 120)
        Summary = $summary
    }
}

function Get-StudioDisplayColorState {
    param([Parameter(Mandatory = $true)][AllowNull()][object]$Connection)

    $color = $null
    $summary = "the XDR is not lit"
    if ($Connection.StudioActive -and $Connection.StudioTargetKey) {
        try {
            $color = Get-StudioDisplayScopedXdrColor -Connection $Connection
            $summary = if ($color) { "HDR supported=$($color.HighDynamicRangeSupported), mode=$($color.ActiveColorMode -replace '^.*_'), flags=$($color.RawFlags)" } else { "Windows gave no colour state" }
        }
        catch { $summary = $_.Exception.Message }
    }
    [pscustomobject]@{
        Known = [bool]$color
        HdrActive = [bool]($color -and $color.ActiveColorMode -eq "DISPLAYCONFIG_ADVANCED_COLOR_MODE_HDR")
        HdrSupported = [bool]($color -and $color.HighDynamicRangeSupported)
        HdrUnsupported = [bool]($color -and -not $color.HighDynamicRangeSupported)
        WcgActive = [bool]($color -and ($color.ActiveColorMode -eq "DISPLAYCONFIG_ADVANCED_COLOR_MODE_WCG" -or $color.WideColorUserEnabled))
        SdrWhiteNits = if ($color -and $null -ne $color.SdrWhiteLevelNits) { [double]$color.SdrWhiteLevelNits } else { 0 }
        Summary = $summary
    }
}

# Tells whether an EDID announces HDR: a CTA extension with an HDR static metadata block (extended tag 6).
function Test-StudioDisplayHdrEdid {
    param([Parameter(Mandatory = $true)][AllowNull()][byte[]]$Edid)

    for ($index = 128; $index -lt $Edid.Length - 1; $index++) {
        if (($Edid[$index] -band 0xE0) -eq 0xE0 -and $Edid[$index + 1] -eq 0x06) { return $true }
    }
    return $false
}

# Tells which monitor Windows sees in the XDR. It is APPAE3A if Windows read the display's own identity and the
# generic MS_0001 otherwise. For the generic one, 5K60 needs this project's monitor driver, whose EDID override
# also announces HDR. NeedsDriver says that this driver is missing.
function Get-StudioDisplayMonitorIdentity {
    param([Parameter(Mandatory = $true)][AllowNull()][object]$Connection)

    $instance = ""
    $driver = $null
    $ready = $false
    $summary = "Windows shows no monitor device for the XDR"
    if ($Connection.StudioMonitorDevicePath) {
        try {
            $instance = Resolve-StudioDisplayMonitorInstanceId -DevicePath $Connection.StudioMonitorDevicePath
            $ready = $instance -notlike 'DISPLAY\MS_0001\*'
            $summary = "monitor $instance"
            if (-not $ready) {
                # The registry gives the same answer in every language of Windows, unlike the text of pnputil, and
                # takes a few milliseconds, unlike Get-PnpDeviceProperty.
                $control = "HKLM:\SYSTEM\CurrentControlSet"
                $driverKey = (Get-ItemProperty -LiteralPath "$control\Enum\$instance" -Name Driver -ErrorAction SilentlyContinue).Driver
                if ($driverKey) { $driver = Get-ItemProperty -LiteralPath "$control\Control\Class\$driverKey" -ErrorAction SilentlyContinue }
                $ours = $driver.InfPath -match '^oem\d+\.inf$' -and $driver.ProviderName -eq "StudioDIsplayWithWindows"
                $edid = (Get-ItemProperty -LiteralPath "$control\Enum\$instance\Device Parameters" -Name EDID -ErrorAction SilentlyContinue).EDID
                $hdrEdid = Test-StudioDisplayHdrEdid -Edid $edid
                $ready = $ours -and $hdrEdid
                $summary += ", driver $($driver.InfPath), this project's driver=$ours, EDID $($edid.Length) bytes, HDR in EDID=$hdrEdid"
            }
        }
        catch {
            $instance = ""
            $ready = $false
            $summary = "the monitor of the XDR could not be read: $($_.Exception.Message)"
        }
    }
    [pscustomobject]@{
        Known = [bool]$instance
        InstanceId = $instance
        IsFallback = $instance -like 'DISPLAY\MS_0001\*'
        NeedsDriver = [bool]($instance -and -not $ready)
        Summary = $summary
    }
}

# Reads everything that decides whether the XDR works as intended. Ready means that it is the only lit display,
# runs at 5120x2880 with 5K60 on offer, has HDR on and lets its brightness be read. The brightness goes over USB, which
# has no time limit. -SkipBrightness leaves it out for a caller that cannot wait. BrightnessOk is null then, because
# nobody knows, and Ready is false, because it is not proven. Such a caller can write its own answer into it later. Width,
# Height and RefreshRate are the present mode as Windows gives it, which may call 60 Hz 59, or 0 if it cannot be read.
function Get-StudioDisplayRuntimeState {
    param([switch]$SkipBrightness)

    $connection = $null
    $connectionText = ""
    try { $connection = Get-StudioDisplayConnectionSnapshot }
    catch { $connectionText = $_.Exception.Message }
    if (-not $connectionText) { $connectionText = if ($connection.Known) { "display=$($connection.Signature)" } else { "Windows gave no display layout (code $($connection.CcdStatus))" } }

    $mode = Get-StudioDisplayModeState -Connection $connection
    $color = Get-StudioDisplayColorState -Connection $connection
    $percent = $null
    $brightnessText = ""
    if (-not $SkipBrightness -and $connection.UsbPresent -ne $false) {
        try { $percent = Get-StudioDisplayBrightnessPercent }
        catch { $brightnessText = $_.Exception.Message }
    }
    $brightnessText = if ($SkipBrightness) { "brightness not read" } elseif ($null -ne $percent) { "brightness $percent%" } else { "brightness unreadable $brightnessText".TrimEnd() }

    $externalOnly = [bool]($connection.Known -and $connection.ExternalOnly)
    [pscustomobject]@{
        Ready = [bool]($externalOnly -and $mode.HasCurrent5K -and $mode.Has5K60Enumerated -and $color.HdrActive -and $null -ne $percent)
        Connection = $connection
        ExternalOnly = $externalOnly
        ModeKnown = $mode.Known
        Width = [int]$mode.Width
        Height = [int]$mode.Height
        RefreshRate = [int]$mode.RefreshRate
        Current5K = $mode.HasCurrent5K
        FiveK60Enumerated = $mode.Has5K60Enumerated
        HdrKnown = $color.Known
        HdrSupported = $color.HdrSupported
        HdrUnsupported = $color.HdrUnsupported
        HdrActive = $color.HdrActive
        BrightnessOk = if ($SkipBrightness) { $null } else { $null -ne $percent }
        BrightnessPercent = $percent
        Detail = "$connectionText; $($mode.Summary); $($color.Summary); $brightnessText"
    }
}

function Wait-StudioDisplayScopedXdrTarget {
    param([Parameter(Mandatory = $true)][string]$ExpectedAdapter, [switch]$WaitForHdrSupport)

    $timer = [Diagnostics.Stopwatch]::StartNew()
    $previous = $null
    $stable = $null
    do {
        $stable = $null
        try {
            $connection = Get-StudioDisplayScopedXdrConnection -ExpectedAdapter $ExpectedAdapter
            if ($connection -and $previous -and $connection.StudioTargetKey -eq $previous.StudioTargetKey -and
                $connection.StudioMonitorDevicePath -eq $previous.StudioMonitorDevicePath) {
                $stable = $connection
                if (-not $WaitForHdrSupport -or (Get-StudioDisplayScopedXdrColor -Connection $stable).HighDynamicRangeSupported -eq $true) {
                    return $stable
                }
            }
            $previous = $connection
        }
        catch {
            # The CCD path can disappear while PnP restarts the monitor.
            $stable = $null
            $previous = $null
        }
        Start-Sleep -Milliseconds 1000
    } while ($timer.Elapsed.TotalSeconds -lt 20)
    $stable
}

function Set-StudioDisplayExternalOnlyByTarget {
    param(
        [Parameter(Mandatory = $true)][string]$ExpectedKey,
        [switch]$ValidateOnly,
        [switch]$ForceApply
    )
    Initialize-StudioDisplayHdrSdrNative
    [StudioDisplayHdrSdrNative]::SetExternalOnlyByTarget($ExpectedKey, $ValidateOnly.IsPresent, $ForceApply.IsPresent)
}

function Set-StudioDisplayHdrSdrBrightness {
    param([Parameter(Mandatory = $true)][int]$Percent)

    Initialize-StudioDisplayHdrSdrNative
    [StudioDisplayHdrSdrNative]::SetBrightness($Percent)
}

# The screenshot guard may change SDR white at any moment, so whatever belongs together happens under its lock.
function Invoke-StudioDisplaySdrWhiteOperation {
    param([Parameter(Mandatory = $true)][scriptblock]$Operation)

    $lock = New-Object System.Threading.Mutex($false, "StudioDisplayHdrSdrWhiteWrite")
    $locked = $false
    try {
        try { $locked = $lock.WaitOne(2000) }
        catch [System.Threading.AbandonedMutexException] { $locked = $true }
        & $Operation
    }
    finally {
        if ($locked) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
}

# Sets the level that the user has chosen with the tray's slider. During a capture, the guard takes any other change
# for steps of a brightness key, so it must forget the level that it wanted to put back on the XDR.
function Set-StudioDisplayChosenBrightness {
    param([Parameter(Mandatory = $true)][int]$Percent)

    Invoke-StudioDisplaySdrWhiteOperation -Operation {
        Set-StudioDisplayHdrSdrBrightness -Percent $Percent
        $holdPath = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\Shared\ScreenshotSdrWhite.txt"
        if ([IO.File]::Exists($holdPath)) {
            try { [IO.File]::WriteAllLines($holdPath, [string[]]([IO.File]::ReadAllLines($holdPath) -notmatch '#(APPAE3A|MS_0001)#')) }
            catch { } # The level is set, and that counts.
        }
    }
}

# While a snipping capture runs, the screenshot guard lowers SDR content for a few seconds. In this file it notes the own
# level of each display, the lowered one and the path of its monitor. Windows counts 80 nits as 1000 there, and one point
# of its slider as 50.
function Get-StudioDisplayScreenshotHoldPath {
    Join-Path $env:LOCALAPPDATA "StudioDisplayTools\Shared\ScreenshotSdrWhite.txt"
}

# Returns the Own and the Lowered percentage of the display with this monitor, or nothing if the guard has not lowered it.
function Get-StudioDisplayScreenshotHold {
    param([AllowEmptyString()][string]$MonitorPath)

    if (-not $MonitorPath) { return }
    $line = "$(Read-StudioDisplaySharedText -Path (Get-StudioDisplayScreenshotHoldPath))" -split "\r?\n" |
        Where-Object { $_ -match '^(\d+) (\d+) (.+)$' -and $Matches[3] -eq $MonitorPath } | Select-Object -First 1
    if ($line) {
        $own, $lowered = ($line -split " ")[0, 1] | ForEach-Object { [Math]::Max(0, [Math]::Min(100, [int][Math]::Round(([int]$_ - 1000) / 50))) }
        [pscustomobject]@{ Own = $own; Lowered = $lowered }
    }
}

# A guard that was ended during a capture leaves SDR content lowered. At its next start it puts that right, but there may
# be none. This does the same for the XDR and returns the level that it has put back. A level that has changed since
# counts as chosen. With HDR off there is nothing to set, so the note stays for the guard.
function Restore-StudioDisplayScreenshotLevel {
    $path = Get-StudioDisplayScreenshotHoldPath
    if (-not [IO.File]::Exists($path)) { return }
    $monitor = (Get-StudioDisplayConnectionSnapshot).StudioMonitorDevicePath
    Invoke-StudioDisplaySdrWhiteOperation -Operation {
        $hold = Get-StudioDisplayScreenshotHold -MonitorPath $monitor
        $hdr = if ($hold) { Get-StudioDisplayHdrSdrBrightness }
        if ($null -eq $hdr) { return }
        if ([int]$hdr.Percent -eq $hold.Lowered) {
            Set-StudioDisplayHdrSdrBrightness -Percent $hold.Own
            $hold.Own
        }
        $others = @([IO.File]::ReadAllLines($path) | Where-Object { $_ -and -not $_.EndsWith(" $monitor", [StringComparison]::OrdinalIgnoreCase) })
        if ($others.Count) { [IO.File]::WriteAllLines($path, [string[]]$others) } else { [IO.File]::Delete($path) }
    }
}

# Returns the text of a file that another program writes or deletes at any moment, or nothing if there is none. It shares
# the file with everyone, so it is never in the way of the other program.
function Read-StudioDisplaySharedText {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not [IO.File]::Exists($Path)) { return }
    $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]"ReadWrite, Delete")
    try { (New-Object IO.StreamReader($stream)).ReadToEnd() }
    finally { $stream.Dispose() }
}

# The XDR and the built-in panel each keep their own brightness. The brightness keys belong to the
# built-in panel whenever it is lit, and to the XDR only while the XDR is lit without it.
function Test-StudioDisplayOwnsBrightnessKeys {
    param([bool]$Previous = $false)

    try { $connection = Get-StudioDisplayConnectionSnapshot }
    catch { return $Previous }
    if (-not $connection.Known) { return $Previous }
    [bool]($connection.StudioActive -and -not $connection.InternalActive)
}

# Tells the tray what a brightness key has just done to the XDR: To is the new level, or -1 if it could not be set. The
# keys are read in programs of their own, and only the tray can show the level. Its hidden window has this title. The
# message says 1 for the brightness of SDR content and 2 for the backlight, also if a key failed before that was known.
# Nothing waits for the tray, and a key works without it.
function Send-StudioDisplayKeyNotice {
    param([Parameter(Mandatory = $true)][int]$To, [string]$Control)

    $kind = if ($Control -eq "HDR SDR content") { 1 } else { 2 }
    try {
        Initialize-StudioDisplayHdrSdrNative
        [void][StudioDisplayHdrSdrNative]::PostNotice("StudioDisplayKeyNotice", $To, $kind)
    }
    catch { Write-Verbose "The tray was not told about a brightness key: $($_.Exception.Message)" }
}

# With HDR on, Windows exposes the brightness of SDR content; otherwise the monitor's own brightness applies. The tray
# hears of every step, also of one that finds the level at its end or fails.
function Step-StudioDisplayBrightness {
    param([Parameter(Mandatory = $true)][int]$Change)

    $notice = @{ To = -1; Control = "" }
    try {
        Invoke-StudioDisplaySdrWhiteOperation -Operation {
            $hdr = Get-StudioDisplayHdrSdrBrightness
            $notice.Control = if ($null -ne $hdr) { "HDR SDR content" } else { "hardware" }
            $from = if ($null -ne $hdr) { [int]$hdr.Percent } else { [int](Get-StudioDisplayBrightnessPercent) }
            $to = [Math]::Max(0, [Math]::Min(100, $from + $Change))
            if ($to -ne $from) {
                if ($null -ne $hdr) { Set-StudioDisplayHdrSdrBrightness -Percent $to }
                else { Set-StudioDisplayBrightnessPercent -Percent $to }
            }
            $notice.To = $to
            [pscustomobject]@{ Control = $notice.Control; From = $from; To = $to }
        }
    }
    finally { Send-StudioDisplayKeyNotice @notice }
}

# WMI has once left every call on this panel unanswered for 20 minutes, hence the time limits.
function Get-InternalPanelBrightness {
    $panel = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBrightness -OperationTimeoutSec 5 -ErrorAction Stop |
        Where-Object { $_.Active } | Select-Object -First 1
    if ($panel) {
        [pscustomobject]@{
            InstanceName = [string]$panel.InstanceName
            Percent = [int]$panel.CurrentBrightness
            Levels = @($panel.Level | ForEach-Object { [int]$_ })
        }
    }
}

function Set-InternalPanelBrightness {
    param([Parameter(Mandatory = $true)][ValidateRange(0,100)][int]$Percent)

    $control = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBrightnessMethods -OperationTimeoutSec 5 -ErrorAction Stop |
        Where-Object { $_.Active } | Select-Object -First 1
    if (-not $control) { throw "Windows offers no brightness control for the built-in panel." }
    Invoke-CimMethod -InputObject $control -MethodName WmiSetBrightness -OperationTimeoutSec 5 -ErrorAction Stop `
        -Arguments @{ Timeout = [uint32]0; Brightness = [byte]$Percent } | Out-Null
}

# Windows stores the built-in panel's brightness separately for each power plan.
function Get-ActivePowerPlan {
    Initialize-StudioDisplayHdrSdrNative
    [StudioDisplayHdrSdrNative]::GetActivePowerPlan()
}

# While only the XDR is lit, a built-in panel at 0% or 100% leaves a brightness key nothing to change, so
# Windows reports no key press. The mirror then rests the dark panel a little away from that end. This
# file holds the panel's own level for each power plan until it is put back.
function Get-InternalPanelHoldPath {
    Join-Path $env:LOCALAPPDATA "StudioDisplayTools\Shared\InternalPanelBrightness.json"
}

function Read-InternalPanelHold {
    $held = @{}
    try {
        $saved = Read-StudioDisplaySharedText -Path (Get-InternalPanelHoldPath) | ConvertFrom-Json -ErrorAction Stop
        foreach ($plan in $saved.PSObject.Properties) {
            $held[$plan.Name] = @{ Own = [int]$plan.Value.Own; Resting = [int]$plan.Value.Resting }
        }
    }
    catch {
        $held = @{}
    }
    $held
}

function Save-InternalPanelHold {
    param([Parameter(Mandatory = $true)][hashtable]$Held)

    $path = Get-InternalPanelHoldPath
    if ($Held.Count -eq 0) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
        return
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
    $Held | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding ascii
}

# Returns the restored level, or nothing when there was nothing to put back.
function Restore-InternalPanelBrightness {
    $held = Read-InternalPanelHold
    $plan = Get-ActivePowerPlan
    $hold = $held[$plan]
    if (-not $hold) { return }

    $panel = Get-InternalPanelBrightness
    if (-not $panel) { return }
    # Any other level was chosen after the panel was put to rest, so it stands.
    $restore = $panel.Percent -eq $hold.Resting
    if ($restore) { Set-InternalPanelBrightness -Percent $hold.Own }
    $held.Remove($plan)
    Save-InternalPanelHold -Held $held
    if ($restore) { $hold.Own }
}

# Brightness keys reach the dark built-in panel while a repair has stopped the mirror. This puts the level back that the
# repair has noted before (Plan, Level and Own, the panel's own level if the mirror rested it at another one). Returns
# From and To, or nothing if there was nothing to do.
function Restore-StudioDisplayPanelLevel {
    param([Parameter(Mandatory = $true)][AllowNull()][object]$Before)

    if ($null -eq $Before.Level -or (Get-ActivePowerPlan) -ne $Before.Plan) { return }
    # A tray that has ended meanwhile no longer rests the panel, so the panel gets its own level then.
    $level = if ((Read-InternalPanelHold).ContainsKey([string]$Before.Plan)) { $Before.Level } else { $Before.Own }
    $present = (Get-InternalPanelBrightness).Percent
    if ($null -eq $present -or $present -eq $level) { return }
    Set-InternalPanelBrightness -Percent $level
    [pscustomobject]@{ From = $present; To = $level }
}

if ($PSBoundParameters.ContainsKey("SetPercent")) {
    Set-StudioDisplayBrightnessPercent -Percent $SetPercent
}

if ($GetPercent) {
    Get-StudioDisplayBrightnessPercent
}
