# Установка запасного сервера на Acer (один раз, от администратора). Сценарии уже лежат в C:\tandem-rezerv.
# Делает: закрытую папку, ключ, который на рабочем сервере умеет только отдать копию, и два задания Планировщика:
#   «Тандем rezerv»            - каждый час, от SYSTEM: забрать копию (zabrat.ps1)
#   «Тандем запасной сервер»   - без расписания: поднять программу, запускает zapas.ps1
# Linux (WSL tandem-rezerv) и образы готовятся отдельно - server/README.md, «Запасной сервер на Acer».
$ErrorActionPreference = 'Stop'
$d = 'C:\tandem-rezerv'
foreach ($p in $d, "$d\kopii", "$d\klyuch", "$d\obrazy") { [void](New-Item -ItemType Directory -Force -Path $p) }
# В копиях коды точек, клиенты и ключи: доступ только Andrew, SYSTEM и администраторам
& icacls $d /inheritance:r /grant:r 'SYSTEM:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' "${env:USERNAME}:(OI)(CI)F" | Out-Null
$k = "$d\klyuch\tandem_rezerv"
if (-not (Test-Path $k)) { & 'C:\Program Files\OpenSSH\ssh-keygen.exe' -q -t ed25519 -f $k -N '""' -C tandem-rezerv-acer }
# ssh от SYSTEM не берёт ключ, если его владелец - обычный пользователь или у того есть к нему доступ
& icacls $k /inheritance:r /grant:r 'SYSTEM:F' '*S-1-5-32-544:F' | Out-Null
& icacls $k /remove:g $env:USERNAME | Out-Null
& icacls $k /setowner '*S-1-5-32-544' | Out-Null
'ключ для рабочего сервера:'; (Get-Content "$k.pub").Trim()

$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File $d\zabrat.ps1"
$t = New-ScheduledTaskTrigger -Once -At (Get-Date -Hour 0 -Minute 20 -Second 0) -RepetitionInterval (New-TimeSpan -Hours 1)
$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -MultipleInstances IgnoreNew
Register-ScheduledTask 'Тандем rezerv' -Action $a -Trigger $t -Settings $s -User SYSTEM -RunLevel Highest -Force `
  -Description 'Раз в час копия учёта Тандема с рабочего сервера (код, база, настройки). Репозиторий tandem-uchet, server/zapas' | Out-Null

$a = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\conhost.exe" -Argument '--headless wsl.exe -d tandem-rezerv -u root -- bash /mnt/c/tandem-rezerv/rabota.sh'
$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
$w = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive
Register-ScheduledTask 'Тандем запасной сервер' -Action $a -Settings $s -Principal $w -Force `
  -Description 'Запасной сервер учёта Тандема: поднимается по команде zapas.ps1, сам не включается' | Out-Null
'задания поставлены'
