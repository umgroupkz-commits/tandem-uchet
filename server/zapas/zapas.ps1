# Запасной сервер учёта Тандема на Acer: включить, выключить, посмотреть. Запускать на Acer (или по ssh) от Andrew.
#   zapas.ps1 proverka   поднять из последней копии и проверить, наружу НЕ открывать (учебная тревога), потом выключить
#   zapas.ps1 pusk       авария: поднять и открыть публичный адрес, напечатать его
#   zapas.ps1 stop       закрыть адрес и выключить (база запасного остаётся, см. «Возврат» в server/README.md)
#   zapas.ps1 chto       что сейчас: копии, работает ли, открыт ли адрес
# Авария - это когда рабочий сервер не отвечает и быстро не вернётся. Два сервера разом работать не должны: продажи
# разойдутся по двум базам. Поэтому pusk сначала сам спрашивает рабочий сервер и при живом ответе отказывается (-Vsyo-ravno - решение владельца).
# Файл в UTF-8 с BOM: иначе PowerShell 5.1 портит кириллицу.
param([ValidateSet('proverka', 'pusk', 'stop', 'chto')][string]$Chto = 'chto', [switch]$VsyoRavno)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$d = 'C:\tandem-rezerv'
$ts = "$env:ProgramFiles\Tailscale\tailscale.exe"
$port = 8443          # 443 на этом компьютере занят другим проектом
$local = 'http://127.0.0.1:8796'
$zadacha = 'Тандем запасной сервер'

function Adres { $n = (& $ts status --json | ConvertFrom-Json).Self.DNSName.TrimEnd('.'); "https://${n}:$port" }
function Rabotaet { try { (Invoke-WebRequest "$local/kassa.html" -UseBasicParsing -TimeoutSec 5 -Headers @{ Accept = 'text/html' }).StatusCode -eq 200 } catch { $false } }
function Osnovnoy { try { (Invoke-WebRequest 'https://uchet.eneshka.kz/kassa.html' -UseBasicParsing -TimeoutSec 10).StatusCode -eq 200 } catch { $false } }
function Podnyat([string]$dop) {
    # Держит Linux включённым задание Планировщика: без него WSL гасит Docker, когда закрывается окно или ssh.
    Set-Content "$d\rezhim.txt" $dop -Encoding ASCII
    Remove-Item "$d\razvernut.log" -ErrorAction SilentlyContinue
    Start-ScheduledTask $zadacha
    $stop = (Get-Date).AddMinutes(6)
    while ((Get-Date) -lt $stop) {
        Start-Sleep -Seconds 2
        $l = if (Test-Path "$d\razvernut.log") { Get-Content "$d\razvernut.log" -Encoding UTF8 } else { @() }
        if ($l -match '^(готово|ошибка)') { break }
    }
    $l
    if (-not ($l -match '^готово')) { throw 'запасной сервер не поднялся, журнал - C:\tandem-rezerv\razvernut.log' }
}
function Pogasit {
    & $ts funnel --https=$port off 2>$null | Out-Null
    Stop-ScheduledTask $zadacha -ErrorAction SilentlyContinue
    wsl -d tandem-rezerv -u root -- bash -c 'cd /opt/tandem-rezerv 2>/dev/null && docker compose --env-file .env stop --timeout 15 >/dev/null 2>&1; pkill -x dockerd; sleep 2' 2>$null | Out-Null
    wsl --terminate tandem-rezerv | Out-Null
}

switch ($Chto) {
    'chto' {
        $k = Get-ChildItem "$d\kopii" -Filter 'rezerv-*.tar' -ErrorAction SilentlyContinue | Sort-Object Name -Descending
        "копий: $(@($k).Count), свежая: $(if ($k) { $k[0].Name + ', ' + [int]((Get-Date) - $k[0].LastWriteTime).TotalMinutes + ' мин назад' } else { 'нет' })"
        "рабочий сервер отвечает: $(if (Osnovnoy) { 'да' } else { 'НЕТ' })"
        "запасной работает: $(if (Rabotaet) { 'да' } else { 'нет' })"
        "публичный адрес: $(if ((& $ts funnel status | Out-String) -match ":$port") { (Adres) + ' открыт' } else { 'закрыт' })"
        'последние записи забора копий:'; Get-Content "$d\zabrat.log" -Encoding UTF8 -Tail 3
    }
    'proverka' {
        Podnyat 'svezhaya'
        "из Windows касса отвечает: $(if (Rabotaet) { 'да' } else { 'НЕТ' })"
        Pogasit
        'проверка окончена, запасной выключен, наружу не открывался'
    }
    'pusk' {
        if ((Osnovnoy) -and -not $VsyoRavno) { 'ОТКАЗ: рабочий сервер https://uchet.eneshka.kz отвечает. Два сервера разом разведут продажи по двум базам.'; exit 2 }
        Podnyat 'svezhaya'
        & $ts funnel --bg --https=$port $local | Out-Null
        Start-Sleep -Seconds 3
        "ЗАПАСНОЙ СЕРВЕР ВКЛЮЧЁН: $(Adres)/kassa.html - касса, $(Adres)/ - отчёт точки, $(Adres)/order.html - заявка, $(Adres)/office.html - бэк-офис"
        'Коды и PIN прежние. Когда рабочий вернётся: сначала zapas.ps1 stop, потом «Возврат» в server/README.md.'
    }
    'stop' { Pogasit; 'запасной выключен, публичный адрес закрыт. База запасного сохранена.' }
}
