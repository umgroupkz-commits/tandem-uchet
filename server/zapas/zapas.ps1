# Запасной сервер учёта Тандема на Acer: включить, выключить, посмотреть. Запускать на Acer (или по ssh) от Andrew.
#   zapas.ps1 proverka   поднять из последней копии и проверить, наружу НЕ открывать (учебная тревога), потом выключить
#   zapas.ps1 pusk       авария: поднять и открыть публичный адрес, напечатать его
#   zapas.ps1 stop       закрыть адрес, снять базу запасного и выгрузку для переноса в iz-zapasnogo и выключить
#                        (дальше - «Возврат на рабочий сервер» в server/README.md)
#   zapas.ps1 vygruzit [-Imya zapas-ГГГГММДД-ЧЧММ] [-S "ГГГГ-ММ-ДД ЧЧ:ММ"]   снять выгрузку для переноса заново из дампа
#   zapas.ps1 chto       что сейчас: копии, работает ли, открыт ли адрес
# Авария - это когда рабочий сервер не отвечает и быстро не вернётся. Два сервера разом работать не должны: продажи
# разойдутся по двум базам. Поэтому pusk сначала сам спрашивает рабочий сервер и при живом ответе отказывает (-VsyoRavno - решение владельца).
# Файл в UTF-8 с BOM: иначе PowerShell 5.1 портит кириллицу.
param([ValidateSet('proverka', 'pusk', 'stop', 'chto', 'vygruzit')][string]$Chto = 'chto', [switch]$VsyoRavno, [string]$Imya, [string]$S)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$d = 'C:\tandem-rezerv'
$ts = "$env:ProgramFiles\Tailscale\tailscale.exe"
$port = 8443          # 443 на этом компьютере занят другим проектом
$local = 'http://127.0.0.1:8796'
$zadacha = 'Тандем запасной сервер'
$boevoy = "$d\boevoy.txt"   # запасной работает в аварию: в его базе то, чего на рабочем нет, и стирать её нельзя

function Adres { $n = (& $ts status --json | ConvertFrom-Json).Self.DNSName.TrimEnd('.'); "https://${n}:$port" }
function Rabotaet { try { (Invoke-WebRequest "$local/kassa.html" -UseBasicParsing -TimeoutSec 5 -Headers @{ Accept = 'text/html' }).StatusCode -eq 200 } catch { $false } }
function Osnovnoy { try { (Invoke-WebRequest 'https://uchet.eneshka.kz/kassa.html' -UseBasicParsing -TimeoutSec 10).StatusCode -eq 200 } catch { $false } }
function Otkryt { (& $ts funnel status | Out-String) -match ":$port" }

function Podnyat([string]$rezhim) {
    # Осталось от прошлого раза (сбой, перезагрузка) - сначала остановить: второй запуск Планировщик молча не делает
    if ((Get-ScheduledTask $zadacha).State -eq 'Running') {
        Stop-ScheduledTask $zadacha
        $ErrorActionPreference = 'Continue'; & wsl.exe --terminate tandem-rezerv 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
        Start-Sleep -Seconds 2
    }
    # Держит Linux включённым задание Планировщика: без него WSL гасит Docker, когда закрывается окно или ssh
    Set-Content "$d\rezhim.txt" $rezhim -Encoding ASCII
    Remove-Item "$d\razvernut.log" -ErrorAction SilentlyContinue
    Start-ScheduledTask $zadacha
    $stop = (Get-Date).AddMinutes(6); $l = @()
    while ((Get-Date) -lt $stop) {
        Start-Sleep -Seconds 2
        $l = @(if (Test-Path "$d\razvernut.log") { Get-Content "$d\razvernut.log" -Encoding UTF8 })
        if ($l -match '^(готово|ошибка)') { break }
    }
    $l | Where-Object { $_ -notmatch '^ (Container|Volume|Network) ' }
    if (-not ($l -match '^готово')) { throw 'запасной сервер не поднялся, журнал - C:\tandem-rezerv\razvernut.log' }
}

function Pogasit {
    # Сообщения программ в stderr при Stop стали бы исключением и оборвали выключение на середине
    $ErrorActionPreference = 'Continue'
    if (Otkryt) { & $ts funnel --https=$port off 2>&1 | Out-Null }
    $o = & wsl.exe -d tandem-rezerv -u root -- bash /mnt/c/tandem-rezerv/pogasit.sh 2>&1
    if ($LASTEXITCODE -ne 0) { throw "запасной НЕ выключен: $o" }
    if ($o) { "$o" }
    Stop-ScheduledTask $zadacha -ErrorAction SilentlyContinue
    & wsl.exe --terminate tandem-rezerv 2>&1 | Out-Null
    if (Otkryt) { throw 'публичный адрес НЕ закрылся: tailscale funnel --https=8443 off' }
}

switch ($Chto) {
    'chto' {
        $k = @(Get-ChildItem "$d\kopii" -Filter 'rezerv-*.tar' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
        "копий: $($k.Count), свежая: $(if ($k) { $k[0].Name + ', ' + [int]((Get-Date) - $k[0].LastWriteTime).TotalMinutes + ' мин назад' } else { 'нет' })"
        "рабочий сервер отвечает: $(if (Osnovnoy) { 'да' } else { 'НЕТ' })"
        "запасной работает: $(if (Rabotaet) { 'да' } else { 'нет' })$(if (Test-Path $boevoy) { ', в аварии с ' + (Get-Content $boevoy) })"
        "публичный адрес: $(if (Otkryt) { (Adres) + ' открыт' } else { 'закрыт' })"
        'последние записи забора копий:'; Get-Content "$d\zabrat.log" -Encoding UTF8 -Tail 3
    }
    'proverka' {
        if (Test-Path $boevoy) { "ОТКАЗ: запасной сейчас в работе с $(Get-Content $boevoy). Проверка стёрла бы его базу."; exit 2 }
        Podnyat 'svezhaya'
        $est = Rabotaet
        Pogasit
        if (-not $est) { throw 'программа поднялась, но из Windows касса не отвечает - в аварию запасной не поможет' }
        'из Windows касса отвечает. Проверка окончена, запасной выключен, наружу не открывался'
    }
    'pusk' {
        if ((Osnovnoy) -and -not $VsyoRavno) { 'ОТКАЗ: рабочий сервер https://uchet.eneshka.kz отвечает. Два сервера разом разведут продажи по двум базам.'; exit 2 }
        # Уже включали и не возвращались (например, Acer перезагрузился) - та же база, не свежая копия
        $zhe = Test-Path $boevoy
        if ($zhe) { "запасной в работе с $(Get-Content $boevoy) - продолжаю с той же базой" }
        Podnyat $(if ($zhe) { 'prodolzhit' } else { 'svezhaya' })
        if (-not (Rabotaet)) { if (-not $zhe) { Pogasit }; throw 'программа поднялась, но касса не отвечает - адрес не открыт' }
        if (-not $zhe) { Set-Content $boevoy (Get-Date -Format 'yyyy-MM-dd HH:mm') -Encoding ASCII }
        $ErrorActionPreference = 'Continue'; & $ts funnel --bg --https=$port $local 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
        Start-Sleep -Seconds 3
        if (-not (Otkryt)) { throw 'программа работает, но публичный адрес не открылся: tailscale funnel status' }
        "ЗАПАСНОЙ СЕРВЕР ВКЛЮЧЁН: $(Adres)/kassa.html - касса, $(Adres)/ - отчёт точки, $(Adres)/order.html - заявка, $(Adres)/zakazy.html - заказы клиентов, $(Adres)/opt.html - опт (водитель), $(Adres)/office.html - бэк-офис"
        'Коды и PIN прежние. Когда рабочий вернётся: сначала zapas.ps1 stop, потом «Возврат» в server/README.md.'
    }
    'stop' { Pogasit; 'запасной выключен, публичный адрес закрыт' }
    'vygruzit' {
        $a = @('-d', 'tandem-rezerv', '-u', 'root', '--', 'bash', '/mnt/c/tandem-rezerv/vygruzit.sh')
        if ($Imya) { $a += $Imya }
        if ($S) { $a += @('--s', $S) }
        $ErrorActionPreference = 'Continue'
        $o = & wsl.exe @a 2>&1; $kod = $LASTEXITCODE
        $o | ForEach-Object { "$_" }
        if (-not (Rabotaet)) { & wsl.exe --terminate tandem-rezerv 2>&1 | Out-Null }
        if ($kod -ne 0) { throw 'выгрузка для переноса не снялась' }
    }
}
