$ErrorActionPreference = 'Stop'
$pub = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC9y9uv8MHvIUk3uJND634+VAXy31FV2kds78d+yppXc treasure-mac-ezpost-windows'
$name = Read-Host 'Name for this server on Tailscale (server7 or server2)'

$msi = "$env:TEMP\tailscale.msi"
Invoke-WebRequest 'https://pkgs.tailscale.com/stable/tailscale-setup-latest-amd64.msi' -OutFile $msi
Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /quiet /norestart" -Wait
# --unattended keeps Tailscale connected after the remote-desktop user logs off
& 'C:\Program Files\Tailscale\tailscale.exe' up --unattended --hostname=$name

$cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*' | Select-Object -First 1
if ($cap.State -ne 'Installed') { Add-WindowsCapability -Online -Name $cap.Name | Out-Null }
Set-Service sshd -StartupType Automatic
Start-Service sshd
New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -Value 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -PropertyType String -Force | Out-Null

$ak = 'C:\ProgramData\ssh\administrators_authorized_keys'
if (-not (Test-Path $ak) -or -not (Select-String -Path $ak -SimpleMatch $pub -Quiet)) { Add-Content -Path $ak -Value $pub }
icacls $ak /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null

# Key-only login, and port 22 reachable from the tailnet only, in case Windows Firewall is ever switched off or opened
$cfg = 'C:\ProgramData\ssh\sshd_config'
(Get-Content $cfg) -replace '^#?\s*PasswordAuthentication\s+.*$', 'PasswordAuthentication no' | Set-Content $cfg
Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
if (-not (Get-NetFirewallRule -Name 'sshd-tailnet-only' -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -Name 'sshd-tailnet-only' -DisplayName 'OpenSSH (tailnet only)' -Direction Inbound -Protocol TCP -LocalPort 22 -RemoteAddress 100.64.0.0/10 -Action Allow | Out-Null
}
Restart-Service sshd

Write-Host ''
Write-Host '---- send this to Treasure ----'
Write-Host "Tailscale IP : $(& 'C:\Program Files\Tailscale\tailscale.exe' ip -4)"
Write-Host "Login user   : $env:USERNAME"
Write-Host "Windows      : $((Get-CimInstance Win32_OperatingSystem).Caption)"
Write-Host "Firewall on  : $((Get-NetFirewallProfile | Where-Object Enabled).Name -join ', ')"
