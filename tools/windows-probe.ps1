# Classic Bluetooth inquiry without pairing or changing bindings.
param([ValidateRange(1,30)][int]$InquiryUnits = 8)
$ErrorActionPreference = "Stop"
if (-not ('BandLink.Radio' -as [type])) {
Add-Type -Path "$PSScriptRoot/Radio.cs"
}
$devices = [BandLink.Radio]::Find($InquiryUnits)
Write-Host "Windows Classic inquiry returned $($devices.Count) devices including cached entries."
foreach ($device in $devices) {
  [pscustomobject]@{
    Name=$device.name
    Suffix=('{0:X4}' -f ($device.address -band 65535))
    Class=('{0:X6}' -f $device.deviceClass)
    Paired=[bool]$device.authenticated
    Connected=[bool]$device.connected
  }
}
