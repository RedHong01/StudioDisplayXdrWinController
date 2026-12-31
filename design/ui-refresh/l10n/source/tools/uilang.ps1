# 只读：Windows 界面语言用不同办法各读一遍
Add-Type -Namespace L10n -Name Ui -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern bool GetUserPreferredUILanguages(uint flags, out uint count, char[] buffer, ref uint size);
[DllImport("kernel32.dll")] public static extern ushort GetUserDefaultUILanguage();
[DllImport("kernel32.dll")] public static extern ushort GetSystemDefaultUILanguage();
[DllImport("kernel32.dll")] public static extern uint GetConsoleOutputCP();
[DllImport("kernel32.dll")] public static extern uint GetOEMCP();
'@
$n = [uint32]0; $size = [uint32]0
[void][L10n.Ui]::GetUserPreferredUILanguages(8, [ref]$n, $null, [ref]$size)
$b = New-Object char[] $size
[void][L10n.Ui]::GetUserPreferredUILanguages(8, [ref]$n, $b, [ref]$size)
"GetUserPreferredUILanguages : " + ((-join $b).Trim([char]0) -split [char]0 -join ' | ')
"GetUserDefaultUILanguage    : " + [Globalization.CultureInfo]::GetCultureInfo([int][L10n.Ui]::GetUserDefaultUILanguage()).Name
"GetSystemDefaultUILanguage  : " + [Globalization.CultureInfo]::GetCultureInfo([int][L10n.Ui]::GetSystemDefaultUILanguage()).Name
"Get-UICulture               : " + (Get-UICulture).Name
"CurrentUICulture            : " + [Threading.Thread]::CurrentThread.CurrentUICulture.Name
"InstalledUICulture          : " + [Globalization.CultureInfo]::InstalledUICulture.Name
"console output code page    : " + [L10n.Ui]::GetConsoleOutputCP() + "   OEM: " + [L10n.Ui]::GetOEMCP()
$k = 'HKCU:\Control Panel\Desktop'
"PreferredUILanguages        : " + ((Get-ItemProperty $k -ErrorAction SilentlyContinue).PreferredUILanguages -join ' | ')
"MachinePreferredUILanguages : " + ((Get-ItemProperty "$k\MuiCached" -ErrorAction SilentlyContinue).MachinePreferredUILanguages -join ' | ')
