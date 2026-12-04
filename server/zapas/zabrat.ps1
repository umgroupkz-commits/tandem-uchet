# Запасной сервер учёта на Acer: раз в час забрать с рабочего сервера код, .env и свежую выгрузку базы.
# Задание Планировщика «Тандем rezerv» (от SYSTEM - работает и без входа в Windows) ставит ustanovit.ps1.
# Куда: C:\tandem-rezerv\kopii\rezerv-ГГГГММДД-ЧЧММ.tar, хранятся последние 72 и по одной за каждый из 30 дней.
# Журнал - zabrat.log, ошибки ssh - zabrat.err. Ключ klyuch\tandem_rezerv на сервере умеет только отдать этот tar.
# Так же устроен резерв бота FBSM (C:\fbsm-rezerv). Файл в UTF-8 с BOM: иначе PowerShell 5.1 портит кириллицу.
$ErrorActionPreference = 'Stop'
$d = 'C:\tandem-rezerv'
$kopii = Join-Path $d 'kopii'
$log = Join-Path $d 'zabrat.log'
$err = Join-Path $d 'zabrat.err'
function Log($t) { Add-Content -Path $log -Value ("{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $t) -Encoding UTF8 }

$lock = Join-Path $d 'zabrat.lock'
if ((Test-Path $lock) -and (Get-Item $lock).LastWriteTime -gt (Get-Date).AddMinutes(-50)) { exit 0 }
Set-Content $lock (Get-Date) -Encoding ASCII
$tmp = Join-Path $d 'proverka'
try {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmm'
    $part = Join-Path $kopii "rezerv-$stamp.tar.part"
    $fin = Join-Path $kopii "rezerv-$stamp.tar"
    $sshArgs = "-i $d\klyuch\tandem_rezerv -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=10 " +
               "-o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=$d\klyuch\known_hosts uzel@213.155.20.51 rezerv"
    $ok = $false
    for ($i = 1; $i -le 5; $i++) {
        Remove-Item $part -ErrorAction SilentlyContinue
        # Start-Process: двоичный поток пишется в файл как есть, и у попытки есть предел - 3 минуты
        $p = Start-Process -FilePath 'C:\Program Files\OpenSSH\ssh.exe' -ArgumentList $sshArgs -RedirectStandardOutput $part -RedirectStandardError $err -NoNewWindow -PassThru
        if (-not $p.WaitForExit(180000)) { $p.Kill(); Start-Sleep -Seconds 2; continue }
        if ((Test-Path $part) -and (Get-Item $part).Length -gt 1MB) {
            # Копия считается целой, только когда сошлись все контрольные суммы, снятые на сервере
            Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
            [void](New-Item -ItemType Directory -Path $tmp)
            & tar.exe -xf $part -C $tmp 2>$null
            if ($LASTEXITCODE -eq 0 -and (Test-Path "$tmp\summy.txt")) {
                $bad = @(Get-Content "$tmp\summy.txt" | Where-Object { $_ -match '\S' } | Where-Object {
                    $h, $n = $_ -split '\s+\*?', 2
                    -not (Test-Path "$tmp\$n") -or (Get-FileHash "$tmp\$n" -Algorithm SHA256).Hash -ne $h })
                if ($bad.Count -eq 0) { $ok = $true; break }
            }
        }
        Start-Sleep -Seconds 10
    }
    if (-not $ok) {
        Remove-Item $part -ErrorAction SilentlyContinue
        $why = if (Test-Path $err) { ((Get-Content $err -ErrorAction SilentlyContinue | Select-Object -Last 1) -replace '\s+', ' ') } else { '' }
        Log "СБОЙ: копия не получена за 5 попыток. $why"
        exit 1
    }
    Move-Item $part $fin -Force
    $snyato = (Get-Content "$tmp\snyato" -Encoding UTF8).Trim(); $ver = (Get-Content "$tmp\versiya").Trim()
    Log ("копия {0}: {1:N1} МБ, снята {2}, код {3}, попытка {4}" -f (Split-Path $fin -Leaf), ((Get-Item $fin).Length / 1MB), $snyato, $ver, $i)
    # Последние 72 часовые и первая копия каждого дня за 30 дней
    $all = @(Get-ChildItem $kopii -Filter 'rezerv-*.tar' | Sort-Object Name -Descending)
    $keep = @($all | Select-Object -First 72) + @($all | Group-Object { $_.Name.Substring(7, 8) } | Sort-Object Name -Descending | Select-Object -First 30 | ForEach-Object { $_.Group | Select-Object -Last 1 })
    $names = @{}; $keep | ForEach-Object { $names[$_.Name] = 1 }
    $all | Where-Object { -not $names.ContainsKey($_.Name) } | Remove-Item -Force
    Get-ChildItem $kopii -Filter '*.part' | Where-Object { $_.LastWriteTime -lt (Get-Date).AddHours(-2) } | Remove-Item -Force
}
finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $lock -ErrorAction SilentlyContinue
}
