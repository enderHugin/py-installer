:: install-windows.cmd
@echo off
rem Instalador para Windows generado por py-installer (no necesita administrador ni tener Python instalado).
rem Este archivo es un .cmd con un script de PowerShell dentro: lo extrae y lo ejecuta.
title __PYI_TITLE__ - instalador
set "PYI_SELF=%~f0"
rem los modulos de Windows PowerShell 5.1 (abierto desde PowerShell 7 heredaria los suyos, que aqui no funcionan)
set "PSModulePath=%ProgramFiles%\WindowsPowerShell\Modules;%SystemRoot%\system32\WindowsPowerShell\v1.0\Modules"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:PYI_SELF); $i=$t.IndexOf('#'+'#PS##'); $p=Join-Path $env:TEMP '__PYI_ID__-setup.ps1'; [IO.File]::WriteAllText($p,$t.Substring($i),(New-Object Text.UTF8Encoding $true)); & powershell -NoProfile -ExecutionPolicy Bypass -File $p %*; exit $LASTEXITCODE"
set "PYI_RC=%ERRORLEVEL%"
rem 1 y 2: fallo en modo consola (se deja leer). Con la ventana (3 y 4) el aviso ya se ha visto en ella.
if "%PYI_RC%"=="1" if not defined PYI_NO_PAUSE pause
if "%PYI_RC%"=="2" if not defined PYI_NO_PAUSE pause
exit /b %PYI_RC%
##PS##
# ---------------------------------------------------------------------------------------------
# Instalador de Windows (py-installer).
# Todo va a carpetas del usuario (sin administrador): consigue un Python propio con "uv" (no toca
# el Python que tengas instalado, si es que tienes alguno), prepara su entorno y deja el programa
# instalado con sus accesos directos, su icono y su entrada en "Aplicaciones instaladas".
# Volver a ejecutarlo actualiza, y retoma o repara lo que un intento anterior dejara a medias.
# Para quitarlo: desde "Aplicaciones instaladas" de Windows, o ejecutando este archivo con "desinstalar".
#
# Se ve una ventana sencilla (dibujo, una frase, una barra de progreso). Antes de tocar nada
# comprueba que se puede instalar (Windows, espacio, conexion) y, si no, lo explica con palabras
# normales. Los detalles tecnicos van solo al registro ("Ver detalles").
#
# Variables opcionales (se ponen con "set" en una ventana de comandos y se ejecuta el instalador desde ahi):
#   <PREFIJO>_INSTALL_DIR=D:\carpeta   instalar en otra carpeta/unidad
#   <PREFIJO>_NO_LAUNCH=1              no abrir el programa al terminar (instalacion desatendida: sin ventana)
#   <PREFIJO>_BASE_URL=https://...     descargar el programa de otra direccion (pruebas)
#   <PREFIJO>_CODIGO=...               el codigo de compra (instaladores de una variante con codigo)
#   PYI_CONSOLE=1                      sin ventana, todo en la consola (como antes)
#   PYI_AUTO=1                         con ventana, pero sin esperar clics (pruebas automaticas)
#   PYI_SHOT=ventana.png               guarda como se ve la ventana al empezar (pruebas, capturas)
# ---------------------------------------------------------------------------------------------
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

# @@PYI_CONFIG@@

function EnvOpt([string]$suffix) { return [Environment]::GetEnvironmentVariable($EnvPrefix + '_' + $suffix) }
if (EnvOpt 'BASE_URL') { $Base = (EnvOpt 'BASE_URL').TrimEnd('/') }
if (EnvOpt 'MIN_FREE_MB') { $MinFreeMb = [int](EnvOpt 'MIN_FREE_MB') }      # pruebas: forzar el aviso de espacio
$Dl = $Base + '/dl'
$Image = if ($ImageFile) { $Dl + '/' + $ImageFile } else { '' }
$Logo  = if ($LogoFile) { $Dl + '/' + $LogoFile } else { '' }
if (EnvOpt 'INSTALL_DIR') {
    $Root = Join-Path (EnvOpt 'INSTALL_DIR') 'data'
    $Prog = Join-Path (EnvOpt 'INSTALL_DIR') 'app'
} else {
    $Root = Join-Path $env:LOCALAPPDATA $Folder
    $Prog = Join-Path $env:LOCALAPPDATA ('Programs\' + $Folder)
}
$Bin    = Join-Path $Root 'bin'
$Rt     = Join-Path $Root 'runtime'
$Stage  = Join-Path $Root 'stage'
$RegKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\' + $AppId
$Total  = 5
$LogDir  = Join-Path $Root 'logs'
$LogFile = Join-Path $LogDir 'instalacion.log'
$VarA    = if ($VarName -match '^(el|la|los|las|un|una) ') { $VarName } else { 'a ' + $VarName }          # 'a Tim', pero 'el arbol'
$Title   = if ($VarName) { 'Instalar ' + $VarName } else { 'Instalar ' + $AppName }
try { New-Item -ItemType Directory -Force -Path $LogDir | Out-Null; Start-Transcript -Path $LogFile -Append -Force | Out-Null } catch { }

# ---- ventana ------------------------------------------------------------------------------------
$script:UI = $null           # controles de la ventana (o $null: todo por la consola)
$script:Action = $null       # boton pulsado: 'ok' (el principal) o 'no' (el otro)
$script:Busy = $false        # instalando: cerrar la ventana pregunta si cancelar
$script:Cancel = $false
$script:Auto = [bool]$env:PYI_AUTO
$script:needChoice = @()
$script:Mutex = $null

class PyiCancel : System.Exception {
    PyiCancel() : base('instalacion cancelada') { }
}

function Pump {
    if ($script:UI) { [System.Windows.Forms.Application]::DoEvents() }
    if ($script:Cancel) { throw [PyiCancel]::new() }
}
function Pump-Sleep([int]$ms) {
    $end = (Get-Date).AddMilliseconds($ms)
    do { Pump; Start-Sleep -Milliseconds 40 } while ((Get-Date) -lt $end)
}

function New-Ui {
    if ($env:PYI_CONSOLE -or (EnvOpt 'NO_LAUNCH')) { if (-not $script:Auto) { return $null } }
    try {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        try {
            Add-Type -Name Win -Namespace PyiUi -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("shell32.dll", CharSet=CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
'@
            [void][PyiUi.Win]::SetProcessDPIAware()
            [void][PyiUi.Win]::SetCurrentProcessExplicitAppUserModelID('pyi.instalador.' + $AppId)          # en la barra de tareas, su icono y no el de PowerShell
        } catch { }
        [System.Windows.Forms.Application]::EnableVisualStyles()
        $f = New-Object System.Windows.Forms.Form
        $f.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
        $f.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
        $f.Text = $Title
        try { if ($env:PYI_EXE) { $f.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($env:PYI_EXE) } } catch { }          # abierto desde un .exe que lo lleva dentro
        $f.ClientSize = New-Object System.Drawing.Size(600, 330)
        $f.FormBorderStyle = 'FixedDialog'
        $f.MaximizeBox = $false
        $f.StartPosition = 'CenterScreen'
        $f.BackColor = [System.Drawing.Color]::White
        $f.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $pic = New-Object System.Windows.Forms.PictureBox
        $pic.SetBounds(22, 22, 150, 150)
        $pic.SizeMode = 'Zoom'
        $brand = New-Object System.Windows.Forms.PictureBox          # el logo de quien lo vende (variantes con logo), bajo el dibujo
        $brand.SetBounds(22, 182, 150, 48)
        $brand.SizeMode = 'Zoom'
        $brand.Visible = $false
        $h = New-Object System.Windows.Forms.Label
        $h.SetBounds(192, 20, 390, 62)
        $h.Font = New-Object System.Drawing.Font('Segoe UI', 15, [System.Drawing.FontStyle]::Bold)
        $h.ForeColor = [System.Drawing.Color]::FromArgb(40, 40, 50)
        $info = New-Object System.Windows.Forms.Label
        $info.SetBounds(192, 84, 390, 136)
        $code = New-Object System.Windows.Forms.TextBox
        $code.SetBounds(192, 160, 390, 30)
        $code.Font = New-Object System.Drawing.Font('Consolas', 13)
        $code.CharacterCasing = 'Upper'
        $code.Visible = $false
        $codeErr = New-Object System.Windows.Forms.Label
        $codeErr.SetBounds(192, 196, 390, 40)
        $codeErr.ForeColor = [System.Drawing.Color]::FromArgb(192, 57, 43)
        $status = New-Object System.Windows.Forms.Label
        $status.SetBounds(22, 236, 560, 22)
        $status.ForeColor = [System.Drawing.Color]::FromArgb(90, 90, 100)
        $bar = New-Object System.Windows.Forms.ProgressBar
        $bar.SetBounds(22, 260, 560, 16)
        $bar.Visible = $false
        $more = New-Object System.Windows.Forms.LinkLabel
        $more.SetBounds(22, 294, 150, 22)
        $more.Text = 'Ver detalles'
        $more.LinkColor = [System.Drawing.Color]::FromArgb(130, 130, 140)
        $more.add_LinkClicked({ try { Start-Process notepad.exe -ArgumentList ('"' + $LogFile + '"') } catch { } })
        $no = New-Object System.Windows.Forms.Button
        $no.SetBounds(372, 288, 100, 32)
        $no.Text = 'Cancelar'
        $no.add_Click({
            if ($script:Busy) {
                $r = [System.Windows.Forms.MessageBox]::Show('¿Cancelar la instalacion? Lo hecho hasta ahora se aprovecha la proxima vez.', $Title, 'YesNo', 'Question')
                if ($r -eq 'Yes') { $script:Cancel = $true }
            } else { $script:Action = 'no' }
        })
        $ok = New-Object System.Windows.Forms.Button
        $ok.SetBounds(482, 288, 100, 32)
        $ok.Text = 'Instalar'
        $ok.add_Click({ $script:Action = 'ok' })
        $f.AcceptButton = $ok
        $f.add_FormClosing({
            param($s, $e)
            if ($script:Busy) {
                $r = [System.Windows.Forms.MessageBox]::Show('¿Cancelar la instalacion? Lo hecho hasta ahora se aprovecha la proxima vez.', $Title, 'YesNo', 'Question')
                if ($r -eq 'Yes') { $script:Cancel = $true }
                $e.Cancel = $true
            } else {
                $script:Action = 'cerrar'
            }
        })
        $f.Controls.AddRange([System.Windows.Forms.Control[]]@($pic, $brand, $h, $info, $code, $codeErr, $status, $bar, $more, $no, $ok))
        $f.Show()
        $f.Activate()
        try { [void][PyiUi.Win]::ShowWindow([PyiUi.Win]::GetConsoleWindow(), 0) } catch { }     # la consola, fuera de la vista
        [System.Windows.Forms.Application]::DoEvents()
        Write-Host '      ventana: si'
        return @{ Form = $f; Pic = $pic; Logo = $brand; Head = $h; Info = $info; Code = $code; CodeErr = $codeErr; Status = $status; Bar = $bar; Ok = $ok; No = $no; More = $more }
    } catch {
        Write-Host ('      ventana: no (' + $_.Exception.Message + ')')
        return $null
    }
}

function Ui-Screen([string]$head, [string]$text, [string]$okText, [string]$noText) {
    # Cambia lo que se ve: titulo, texto y botones ('' = boton oculto)
    $u = $script:UI
    if (-not $u) { if ($head) { Write-Host ''; Write-Host ('  ' + $head) -ForegroundColor Yellow }; if ($text) { Write-Host ('  ' + $text) }; return }
    $u.Head.Text = $head
    $u.Info.Text = $text
    $u.Ok.Text = $okText; $u.Ok.Visible = [bool]$okText
    $u.No.Text = $noText; $u.No.Visible = [bool]$noText
    [System.Windows.Forms.Application]::DoEvents()
}
function Ui-Progress([int]$pct, [string]$text) {
    $u = $script:UI
    if (-not $u) { return }
    $u.Bar.Visible = $true
    $u.Bar.Style = 'Continuous'
    $u.Bar.Value = [math]::Max(0, [math]::Min(100, $pct))
    if ($text) { $u.Status.Text = $text }
    [System.Windows.Forms.Application]::DoEvents()
}
function Ui-Busy([string]$text) {
    # algo largo sin porcentaje: la barra se mueve sola
    $u = $script:UI
    if (-not $u) { return }
    $u.Bar.Visible = $true
    $u.Bar.Style = 'Marquee'
    $u.Bar.MarqueeAnimationSpeed = 30
    if ($text) { $u.Status.Text = $text }
    [System.Windows.Forms.Application]::DoEvents()
}
function Wait-Action {
    # Espera a que se pulse un boton (o se cierre la ventana). En consola o automatico: 'ok' sin esperar.
    if (-not $script:UI -or $script:Auto) { return 'ok' }
    $script:Action = $null
    while (-not $script:Action) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 40 }
    $a = $script:Action; $script:Action = $null
    return $a
}
function Ui-Image([string]$url, [string]$box = 'Pic') {
    # el dibujo de la ventana ($box = 'Pic') o el logo ('Logo'); si no se puede bajar, la ventana sigue sin el
    if (-not $script:UI -or -not $url) { return }
    try {
        $tmp = Join-Path $env:TEMP ('pyi-' + $AppId + '-' + $box + [IO.Path]::GetExtension($url))
        Get-File $url $tmp 20 1
        $bytes = [IO.File]::ReadAllBytes($tmp)
        $script:UI[$box].Image = [System.Drawing.Image]::FromStream((New-Object IO.MemoryStream(, $bytes)))
        $script:UI[$box].Visible = $true
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    } catch { Say ('sin ' + $(if ($box -eq 'Logo') { 'logo' } else { 'dibujo' }) + ': ' + $_.Exception.Message) }
}
function Ui-Shot {
    # PYI_SHOT=archivo.png: guarda como se ve la ventana (pruebas y capturas para la documentacion)
    $u = $script:UI
    if (-not $u -or -not $env:PYI_SHOT) { return }
    try {
        [System.Windows.Forms.Application]::DoEvents()
        $bmp = New-Object System.Drawing.Bitmap($u.Form.Width, $u.Form.Height)
        $u.Form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $u.Form.Width, $u.Form.Height)))
        $bmp.Save($env:PYI_SHOT, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        Say ('captura: ' + $env:PYI_SHOT)
    } catch { Say ('sin captura: ' + $_.Exception.Message) }
}

function Step([int]$n, [string]$text) {
    Write-Host ''
    Write-Host ("[{0}/{1}] {2}" -f $n, $Total, $text) -ForegroundColor Cyan
}
function Say([string]$text) { Write-Host ('      ' + $text) }

# Un problema que se explica con palabras normales (sin trazas): se ve en la ventana tal cual.
class PyiProblem : System.Exception {
    [bool]$Retry
    PyiProblem([string]$m, [bool]$r) : base($m) {
        $this.Retry = $r
    }
}
function Problem([string]$text, [bool]$retry = $true) { throw [PyiProblem]::new($text, $retry) }

function Get-File([string]$url, [string]$dest, [int]$timeoutSec = 180, [int]$tries = 3) {
    # Invoke-WebRequest puede quedarse colgado sin fallar si la conexion se atasca a medias: se
    # lanza en un job con limite de tiempo real (varios intentos, espera creciente) y se va avisando de
    # lo descargado para que no parezca colgado mientras avanza. La ventana sigue respondiendo.
    $last = $null
    $dir = Split-Path -Parent $dest
    if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    for ($try = 1; $try -le $tries; $try++) {
        if (Test-Path $dest) { Remove-Item $dest -Force -ErrorAction SilentlyContinue }
        $job = $null
        try {
            $job = Start-Job -ScriptBlock {
                param($u, $d)
                $ProgressPreference = 'SilentlyContinue'
                try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
                Invoke-WebRequest -UseBasicParsing -Uri $u -OutFile $d
            } -ArgumentList $url, $dest
            $deadline = (Get-Date).AddSeconds($timeoutSec)
            $lastMb = -1
            while ($job.State -eq 'Running' -and (Get-Date) -lt $deadline) {
                Pump-Sleep 400
                if (Test-Path $dest) {
                    $mb = [math]::Floor((Get-Item $dest).Length / 1MB)
                    if ($mb -gt $lastMb -and $mb -gt 0) { Say ('... ' + $mb + ' MB'); $lastMb = $mb }
                }
            }
            if ($job.State -eq 'Running') {
                Stop-Job -Job $job -ErrorAction SilentlyContinue
                throw ('la descarga no termino en ' + $timeoutSec + 's (conexion muy lenta o atascada)')
            }
            Receive-Job -Job $job -ErrorAction Stop | Out-Null
            if ((Get-Item $dest -ErrorAction SilentlyContinue).Length -gt 0) { return }
            throw 'el archivo descargado esta vacio'
        } catch [PyiCancel] {
            throw
        } catch {
            $last = $_
            if ([string]$_ -match 'espacio en disco|not enough space|disk.*full|0x80070070') {
                Problem ('El disco esta lleno.' + "`n`n" + 'Libera espacio (vacia la Papelera, borra descargas o programas que no uses) y pulsa Reintentar.')
            }
        } finally {
            if ($job) { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue }
        }
        if ($try -lt $tries) { Pump-Sleep (2000 * $try) }
    }
    throw ("No se pudo descargar " + $url + " (" + $last + "). Comprueba tu conexion a internet.")
}

function Quote-Arg([string]$a) {
    # comillas como las entiende un programa de Windows (barras antes de una comilla, dobladas)
    if ($a -ne '' -and $a -notmatch '[\s"]') { return $a }
    $s = '"'; $bs = 0
    foreach ($ch in $a.ToCharArray()) {
        if ($ch -eq '\') { $bs++; continue }
        if ($ch -eq '"') { $s += ('\' * ($bs * 2 + 1)) + '"'; $bs = 0; continue }
        $s += ('\' * $bs) + $ch; $bs = 0
    }
    return $s + ('\' * ($bs * 2)) + '"'
}

function Run-Native([string]$exe, [string[]]$nativeArgs) {
    # El programa corre aparte y la ventana sigue respondiendo mientras tanto. Su salida (tambien la
    # de error) se lee entera al terminar, para decidir que hacer y dejarla en el registro.
    $out = Join-Path $env:TEMP ('pyi-' + [guid]::NewGuid().ToString('N') + '.txt')
    $err = $out + '.err'
    $o = @(); $rc = 99
    try {
        $sp = @{ FilePath = $exe; NoNewWindow = $true; PassThru = $true; RedirectStandardOutput = $out; RedirectStandardError = $err }
        $argStr = (@($nativeArgs) | ForEach-Object { Quote-Arg ([string]$_) }) -join ' '
        if ($argStr) { $sp['ArgumentList'] = $argStr }
        $p = Start-Process @sp
        $null = $p.Handle                  # sin esto, ExitCode puede salir vacio
        while (-not $p.HasExited) {
            if ($script:Cancel) { try { $p.Kill() } catch { } }
            Pump-Sleep 120
        }
        $p.WaitForExit()
        $rc = $p.ExitCode
    } catch [PyiCancel] {
        throw
    } catch {
        $o += [string]$_
    } finally {
        foreach ($f in @($out, $err)) {
            if (Test-Path $f) { $o += @(Get-Content -LiteralPath $f -ErrorAction SilentlyContinue | ForEach-Object { [string]$_ }); Remove-Item $f -Force -ErrorAction SilentlyContinue }
        }
    }
    return @{ rc = $rc; out = @($o) }
}
function Tail($r, [int]$n = 4) { return (($r.out | Where-Object { $_.Trim() } | Select-Object -Last $n) -join ' | ') }

# Lo que este abierto del programa: lo que corre desde su carpeta (python con algo de ella, como el programa o
# un lanzador de una version anterior, sus .exe, los
# procesos de paginas web de Qt...) y lo que esos hayan lanzado. Con close_any, tambien el mismo programa
# arrancado desde otra carpeta (otra copia). Si quedara algo, tendria cogidos archivos que hay que sustituir.
function Get-Running {
    $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    $pat = '*' + [Management.Automation.WildcardPattern]::Escape($Prog) + '*'
    $ent = '*' + [Management.Automation.WildcardPattern]::Escape($Entry) + '*'
    $main = @($all | Where-Object { $_.ProcessId -ne $PID -and (
        ($_.Name -like 'python*' -and $_.CommandLine -and $_.CommandLine -like $pat) -or
        ($CloseAny -and $_.Name -like 'python*' -and $_.CommandLine -and $_.CommandLine -like $ent) -or
        ($_.ExecutablePath -and $_.ExecutablePath -like $pat -and $_.Name -notlike 'python*') ) })
    $ids = @($main | ForEach-Object { $_.ProcessId })
    $kids = @($all | Where-Object { $ids -contains $_.ParentProcessId -and $_.ProcessId -ne $PID })
    return @($main + $kids)
}
function Stop-Running {
    for ($round = 0; $round -lt 3; $round++) {
        $p = @(Get-Running)
        if ($p.Count -eq 0) { return }
        if ($round -eq 0) { Say ('cerrando ' + $AppName + ' (' + $p.Count + ' procesos abiertos)') }
        foreach ($x in $p) { Stop-Process -Id $x.ProcessId -Force -ErrorAction SilentlyContinue }
        foreach ($x in $p) { try { Wait-Process -Id $x.ProcessId -Timeout 5 -ErrorAction SilentlyContinue } catch { } }
        Pump-Sleep 500
    }
    if (@(Get-Running).Count -gt 0) {
        Problem ($AppName + ' esta abierto y no se puede cerrar desde aqui.' + "`n`n" + 'Cierralo (su icono junto al reloj > Salir) y pulsa Reintentar.')
    }
}

function Show-Box([string]$text, [string]$icon) {
    if (EnvOpt 'NO_LAUNCH') { return }   # instalacion desatendida: sin ventanas que esperen un clic
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($text, $AppName, 'OK', $icon)
    } catch { }
}

function Expand-Picked([string]$archive, [string[]]$names, [string]$destDir) {
    # Saca de un .zip (o .tar.gz) solo los archivos con esos nombres, esten en la subcarpeta que esten.
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    $got = @()
    if ($archive -match '\.zip$') {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $z = [System.IO.Compression.ZipFile]::OpenRead($archive)
        try {
            foreach ($n in $names) {
                $e = $z.Entries | Where-Object { $_.Name -eq $n } | Select-Object -First 1
                if ($e) { [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $destDir $n), $true); $got += $n }
            }
        } finally { $z.Dispose() }
    } else {
        $tmp = $archive + '.d'
        if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        & tar.exe -xzf $archive -C $tmp
        foreach ($n in $names) {
            $f = Get-ChildItem -Path $tmp -Recurse -File -Filter $n | Select-Object -First 1
            if ($f) { Copy-Item $f.FullName (Join-Path $destDir $n) -Force; $got += $n }
        }
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    return $got
}

# ---- codigo de compra (instaladores de una variante con codigo) ----------------------------------
function Test-Codigo([string]$t) {
    # Devuelve el codigo bien escrito (PREFIJO-XXXX-...) o '' si no vale. crockford16: 16 caracteres en
    # base 32 de Crockford (sin I, L, O ni U), el ultimo de control; da igual mayusculas, guiones y el prefijo.
    $pre = $CodePrefix.ToUpper()
    $s = ($t.ToUpper() -replace '[^A-Z0-9]', '')
    if (-not $s) { return '' }
    if ($CodeCheck -ne 'crockford16') {
        if ($pre -and -not $s.StartsWith($pre)) { $s = $pre + $s }
        return $s
    }
    $A = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'
    if ($pre -and $s.StartsWith($pre) -and $s.Length -eq ($pre.Length + 16)) { $s = $s.Substring($pre.Length) }
    $s = $s.Replace('O', '0').Replace('I', '1').Replace('L', '1')
    if ($s.Length -ne 16) { return '' }
    $sum = 0
    for ($i = 0; $i -lt 15; $i++) {
        $v = $A.IndexOf([string]$s[$i])
        if ($v -lt 0) { return '' }
        $sum += ($i + 1) * $v
    }
    if ($A.IndexOf([string]$s[15]) -lt 0 -or [string]$A[$sum % 31] -ne [string]$s[15]) { return '' }
    $body = $s.Substring(0, 4) + '-' + $s.Substring(4, 4) + '-' + $s.Substring(8, 4) + '-' + $s.Substring(12, 4)
    if ($pre) { return $pre + '-' + $body } else { return $body }
}

# ---- requisitos: todo lo que se puede saber antes de empezar --------------------------------------
function Test-Hosts([string[]]$urls) {
    # Que direcciones no contestan (en un job, con tiempo limite, sin congelar la ventana)
    $job = Start-Job -ScriptBlock {
        param($list)
        $ProgressPreference = 'SilentlyContinue'
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
        foreach ($u in $list) {
            $ok = $false
            for ($i = 0; $i -lt 2 -and -not $ok; $i++) {
                try { Invoke-WebRequest -UseBasicParsing -Uri $u -Method Get -TimeoutSec 20 | Out-Null; $ok = $true } catch { Start-Sleep -Seconds 1 }
            }
            if (-not $ok) { $u }
        }
    } -ArgumentList (, $urls)
    $deadline = (Get-Date).AddSeconds(90)
    while ($job.State -eq 'Running' -and (Get-Date) -lt $deadline) { Pump-Sleep 250 }
    if ($job.State -eq 'Running') { Stop-Job $job -ErrorAction SilentlyContinue; Remove-Job $job -Force -ErrorAction SilentlyContinue; return $urls }
    $bad = @(Receive-Job -Job $job -ErrorAction SilentlyContinue)
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    return $bad
}

function Test-Requisitos {
    Say ('Windows ' + [Environment]::OSVersion.Version + ' | PowerShell ' + $PSVersionTable.PSVersion + ' | procesador ' + $env:PROCESSOR_ARCHITECTURE + ' | usuario ' + $env:USERNAME)
    Say ('programa en ' + $Prog)
    if (-not [Environment]::Is64BitOperatingSystem) {
        Problem ('Este ordenador tiene un Windows de 32 bits, y ' + $AppName + ' necesita uno de 64 bits.') $false
    }
    $build = [Environment]::OSVersion.Version.Build
    if ([Environment]::OSVersion.Version.Major -lt 10 -or $build -lt 17763) {
        Problem ('Hace falta Windows 10 (de 2018 o posterior) o Windows 11, y este ordenador tiene uno mas antiguo.') $false
    }
    # otro instalador del mismo programa en marcha
    $script:Mutex = New-Object System.Threading.Mutex($false, ('Local\pyi-' + $AppId))
    try { $mine = $script:Mutex.WaitOne(0) } catch { $mine = $true }          # abandonado: un instalador anterior se cerro de golpe
    if (-not $mine) { Problem ('Ya hay otro instalador de ' + $AppName + ' en marcha. Espera a que termine (o cierralo) y pulsa Reintentar.') }
    # espacio (en la unidad donde se instala): sin el, las librerias quedarian a medias
    $need = $MinFreeMb
    if (Test-Path (Join-Path $Prog (Join-Path $VenvDir 'pyvenv.cfg'))) { $need = [math]::Max(300, [int]($MinFreeMb / 2)) }   # actualizar o reparar
    try {
        New-Item -ItemType Directory -Force -Path $Root | Out-Null
        $drv = (Get-Item $Root).PSDrive.Name
        $free = [math]::Floor((Get-PSDrive -Name $drv).Free / 1MB)
        Say ('espacio libre en ' + $drv + ': ' + $free + ' MB (hacen falta unos ' + $need + ' MB)')
        if ($free -lt $need) {
            $gb = { param($mb) if ($mb -ge 1024) { '{0:N1} GB' -f ($mb / 1024) } else { [string]$mb + ' MB' } }
            Problem ('No hay espacio suficiente en el disco ' + $drv + ': hacen falta unos ' + (& $gb $need) + ' y quedan ' + (& $gb $free) + '.' + "`n`n" +
                     'Libera espacio (vacia la Papelera, borra descargas o programas que no uses) y pulsa Reintentar.')
        }
    } catch [PyiProblem] { throw } catch { Say ('no se pudo mirar el espacio libre: ' + $_.Exception.Message) }
    # conexion con todo lo que hace falta descargar
    $urls = @(($Dl + '/VERSION'), 'https://pypi.org/simple/six/')      # parentesis: la coma va antes que el +
    $hasPy = @(Get-ChildItem -LiteralPath $Rt -Directory -Filter 'cpython-*' -ErrorAction SilentlyContinue).Count -gt 0
    if (-not (Test-Path (Join-Path $Bin 'uv.exe')) -or -not $hasPy) { $urls += 'https://github.com/astral-sh/uv/releases' }
    $bad = @(Test-Hosts $urls)
    if ($bad.Count -gt 0) {
        Say ('sin respuesta: ' + ($bad -join ', '))
        if ($bad.Count -eq $urls.Count) { Problem 'No hay conexion a internet. Conectate y pulsa Reintentar.' }
        Problem ('Algo esta bloqueando la conexion con lo que hace falta descargar (puede ser un cortafuegos, un antivirus o la red del trabajo).' + "`n`n" + 'Prueba con otra conexion y pulsa Reintentar.')
    }
    Say 'requisitos: bien'
}

# ---- librerias completas: cada archivo que dice su lista (RECORD) esta en su sitio ---------------
function Test-Libs([string]$vpy) {
    # Devuelve los paquetes a los que les falta algun archivo ('pkg==version ...'). Una instalacion
    # interrumpida (disco lleno, antivirus, corte) deja paquetes que se importan pero no funcionan.
    # No se importa nada: solo se miran archivos.
    $chk = Join-Path $env:TEMP ('pyi-' + $AppId + '-libs.py')
    # Se lee el RECORD tal cual: Distribution.files (Python 3.12+) ya se salta los archivos que faltan.
    # Los que van fuera de site-packages (../Scripts/*.exe) no cuentan: sin ellos el programa funciona.
    Set-Content -Path $chk -Encoding ASCII -Value @'
import csv, importlib.metadata as m, os
bad = []
for d in m.distributions():
    try:
        rec = d.read_text('RECORD')
        if not rec:
            continue
        base = str(d.locate_file(''))
        for row in csv.reader(rec.splitlines()):
            p = row[0].replace('\\', '/') if row else ''
            if not p or p.startswith('../') or '__pycache__' in p or p.endswith('.pyc'):
                continue
            if not os.path.exists(os.path.join(base, p)):
                bad.append('%s==%s' % (d.metadata['Name'], d.version))
                break
    except Exception:
        pass
print(' '.join(bad) if bad else 'OK')
'@
    $r = Run-Native $vpy @($chk)
    Remove-Item $chk -Force -ErrorAction SilentlyContinue
    $o = (($r.out | Where-Object { $_.Trim() }) | Select-Object -Last 1)
    if ($r.rc -ne 0 -or -not $o) { Say ('no se pudo comprobar las librerias: ' + (Tail $r)); return '' }
    if ($o.Trim() -eq 'OK') { return '' }
    return $o.Trim()
}

# ---- "desinstalar" directo (sin pasar por el Panel de control) --------------------------------
if ($args.Count -ge 1 -and $args[0] -eq 'desinstalar') {
    $u = Join-Path $Root 'uninstall.ps1'
    if (Test-Path $u) { & powershell -NoProfile -ExecutionPolicy Bypass -File $u @($args | Select-Object -Skip 1) }
    else { Write-Host ('  ' + $AppName + ' no parece estar instalado.') }
    try { Stop-Transcript | Out-Null } catch { }
    exit 0
}

# =============================================================================================
# La instalacion, paso a paso (se llama otra vez con "Reintentar": retoma lo que ya estaba)
# =============================================================================================
function Install-All {
    New-Item -ItemType Directory -Force -Path $Root, $Bin, $Rt, $Stage, $Prog | Out-Null
    Stop-Running
    $env:UV_CACHE_DIR = Join-Path $Root 'uv-cache'       # descargas en una cache propia: se borra al terminar bien

    # --- 1) uv: una herramienta de un solo archivo que descarga y gestiona Python -----------------------------------
    Step 1 'Preparando el gestor de Python (uv)'
    Ui-Progress 8 'Preparando lo necesario (1 de 4)...'
    $script:uv = Join-Path $Bin 'uv.exe'
    $uv = $script:uv
    $uvOk = $false
    if (Test-Path $uv) { $r = Run-Native $uv @('--version'); $uvOk = ($r.rc -eq 0) }
    if ($uvOk) {
        Say 'ya estaba instalado'
    } else {
        $zip = Join-Path $Root 'uv.zip'
        # Siempre la de 64 bits Intel/AMD: en Windows ARM funciona emulada y evita librerias que aun no existen para ARM.
        Get-File 'https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-pc-windows-msvc.zip' $zip
        $tmp = Join-Path $Root 'uv-tmp'
        if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $found = Get-ChildItem -Path $tmp -Recurse -Filter 'uv.exe' | Select-Object -First 1
        if (-not $found) { throw 'El archivo descargado de uv no contiene uv.exe.' }
        Copy-Item $found.FullName $uv -Force
        Remove-Item -Recurse -Force $tmp, $zip
        Say 'listo'
    }

    # --- 2) Python propio (no toca el Python que tengas instalado) --------------------------------------------------
    Step 2 ('Preparando Python ' + $PyVer)
    Ui-Progress 14 'Preparando lo necesario (1 de 4)...'
    $env:UV_PYTHON_BIN_DIR = Join-Path $Bin 'python'   # que uv no deje python.exe en ~\.local\bin
    $env:UV_PYTHON_PREFERENCE = 'only-managed'
    $env:UV_PYTHON_DOWNLOADS = 'automatic'
    $env:UV_NO_PROGRESS = '1'
    # uv no lee el proxy de Windows: si PowerShell llega a GitHub por uno, se lo pasamos.
    if (-not ($env:HTTPS_PROXY -or $env:https_proxy)) {
        try {
            $sp = [Net.WebRequest]::GetSystemWebProxy(); $tu = [Uri]'https://github.com'
            if (-not $sp.IsBypassed($tu)) { $pu = $sp.GetProxy($tu); if ($pu -and $pu.AbsoluteUri -ne $tu.AbsoluteUri) { $env:HTTPS_PROXY = $pu.AbsoluteUri; Say ('proxy del sistema: ' + $pu.AbsoluteUri) } }
        } catch { }
    }
    $py = $null; $uvTail = ''
    $tries = @(
        @{ n = 'normal'; dir = $Rt; env = @{} },
        @{ n = 'carpeta nueva y certificados de Windows'; dir = (Join-Path $Root 'py2'); env = @{ UV_SYSTEM_CERTS = '1' } },
        @{ n = 'carpeta corta y conexion lenta'; dir = (Join-Path $env:LOCALAPPDATA ($AppId + '-py')); env = @{ UV_SYSTEM_CERTS = '1'; UV_HTTP_TIMEOUT = '300'; UV_CONCURRENT_DOWNLOADS = '1' } }
    )
    foreach ($t in $tries) {
        foreach ($k in $t.env.Keys) { Set-Item -Path ('Env:' + $k) -Value $t.env[$k] }
        if ($t -ne $tries[0]) { Say ('reintentando con ' + $t.n + '...') }
        New-Item -ItemType Directory -Force -Path $t.dir | Out-Null
        $env:UV_PYTHON_INSTALL_DIR = $t.dir
        # una carpeta de un intento anterior a medias (sin Lib\os.py) hace que uv falle al escribir dentro de ella
        Get-ChildItem -LiteralPath $t.dir -Directory -Filter ('cpython-' + $PyVer + '*') -ErrorAction SilentlyContinue |
            Where-Object { -not (Test-Path (Join-Path $_.FullName 'Lib\os.py')) } |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
        $r = Run-Native $uv @('python', 'install', $PyVer)
        $r.out | ForEach-Object { Say $_ }
        if ($r.rc -eq 0) {
            $f = Run-Native $uv @('python', 'find', $PyVer)
            if ($f.rc -eq 0 -and $f.out) { $py = ([string]($f.out | Where-Object { $_.Trim() } | Select-Object -First 1)).Trim(); if ($py) { break } }
        }
        $uvTail = Tail $r
        Pump-Sleep 2000
    }
    if (-not $py -or -not (Test-Path $py)) {
        # Plan B: bajar Python con PowerShell (que si respeta tu proxy y tus certificados) y descomprimirlo con tar.
        Say 'uv no pudo bajar Python; probando una descarga directa...'
        try {
            $rel = Invoke-RestMethod -UseBasicParsing -Uri 'https://api.github.com/repos/astral-sh/python-build-standalone/releases/latest'
            $rx = '^cpython-' + [regex]::Escape($PyVer) + '\.\d+\+\d+-x86_64-pc-windows-msvc-install_only(_stripped)?\.tar\.gz$'
            $as = @($rel.assets | Where-Object { $_.name -match $rx }) | Select-Object -First 1
            if (-not $as) { throw ('no hay Python ' + $PyVer + ' para Windows en la ultima version publicada') }
            $tgz = Join-Path $Root 'python.tar.gz'
            Get-File $as.browser_download_url $tgz 480
            $dest = Join-Path $Rt ('manual-' + $PyVer)
            if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
            New-Item -ItemType Directory -Force -Path $dest | Out-Null
            $r = Run-Native 'tar.exe' @('-xzf', $tgz, '-C', $dest)
            if ($r.rc -ne 0) { throw ('tar fallo (codigo ' + $r.rc + ')') }
            Remove-Item $tgz -Force -ErrorAction SilentlyContinue
            $cand = Join-Path $dest 'python\python.exe'
            if (-not (Test-Path $cand)) { throw 'el archivo descargado no contiene python.exe' }
            $r = Run-Native $cand @('-c', 'import sys; print(sys.version)')
            if ($r.rc -ne 0) { throw 'el Python descargado no arranca' }
            $py = $cand
        } catch [PyiCancel] { throw } catch [PyiProblem] { throw } catch { $uvTail += ' | descarga directa: ' + $_.Exception.Message }
    }
    if (-not $py -or -not (Test-Path $py)) {
        Say ('ultimos mensajes: ' + $uvTail)
        Problem ('No se pudo preparar Python, que ' + $AppName + ' necesita.' + "`n`n" + 'Suele ser un antivirus que borra archivos mientras se descomprimen, o un cortafuegos que bloquea GitHub. Prueba a pausar el antivirus unos minutos y pulsa Reintentar.')
    }
    Say $py
    $script:py = $py
    if ($CheckCode -match 'tkinter') {
        # comprobacion temprana: mejor saber aqui que el Python descargado trae Tcl/Tk roto que al abrir el programa
        $r = Run-Native $py @('-c', 'import tkinter; tkinter.Tcl()')
        if ($r.rc -ne 0) { Say (Tail $r); Problem ('El Python descargado no funciona bien en este ordenador. Pulsa Reintentar; si sigue fallando, cuentalo en ' + $IssuesUrl) }
    }

    # --- 3) el programa --------------------------------------------------------------------------------------------
    Step 3 ('Descargando ' + $AppName)
    Ui-Progress 22 ('Descargando ' + $AppName + ' (2 de 4)...')
    foreach ($f in $Files) { Get-File ($Dl + '/' + $f) (Join-Path $Stage $f) }
    Get-File ($Dl + '/VERSION') (Join-Path $Stage 'VERSION')
    if ($HasIco) { try { Get-File ($Dl + '/icon.ico') (Join-Path $Stage 'icon.ico') } catch [PyiCancel] { throw } catch { Say 'no se pudo bajar el icono (se sigue sin el)' } }
    if ($DataZip) {
        try {
            $dz = Join-Path $Stage $DataZip
            Get-File ($Dl + '/' + $DataZip) $dz
            Expand-Archive -LiteralPath $dz -DestinationPath (Join-Path $Stage 'data') -Force
            Remove-Item $dz -Force
        } catch [PyiCancel] { throw } catch { Say ('no se pudieron bajar los datos iniciales (se omiten): ' + $_.Exception.Message) }
    }
    $script:version = (Get-Content (Join-Path $Stage 'VERSION') -Raw).Trim()
    Say ('version ' + $script:version)

    # --- 4) entorno con sus librerias (la parte lenta) --------------------------------------------------------------
    Step 4 'Instalando el programa y sus librerias'
    Ui-Progress 30 'Instalando (3 de 4)... es lo que mas tarda: unos minutos'
    Stop-Running                                         # por si se abrio mientras descargaba
    foreach ($f in $Files + @('VERSION')) {
        $dst = Join-Path $Prog $f
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
        Copy-Item (Join-Path $Stage $f) $dst -Force
    }
    if (Test-Path (Join-Path $Stage 'icon.ico')) { Copy-Item (Join-Path $Stage 'icon.ico') (Join-Path $Prog 'icon.ico') -Force }
    if (Test-Path (Join-Path $Stage 'data')) {
        # los datos iniciales no pisan lo que ya tengas (una reinstalacion conserva tus cambios); con replace = true
        # son archivos del programa (plantillas, fuentes...) y se sustituyen por los nuevos
        Get-ChildItem -LiteralPath (Join-Path $Stage 'data') -Recurse -File | ForEach-Object {
            $rel = $_.FullName.Substring((Join-Path $Stage 'data').Length).TrimStart('\')
            $dst = Join-Path $Prog $rel
            if ($DataReplace -or -not (Test-Path $dst)) { New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null; Copy-Item $_.FullName $dst -Force }
        }
    }
    $venv = Join-Path $Prog $VenvDir
    $vpy  = Join-Path $venv 'Scripts\python.exe'
    $vpyw = Join-Path $venv 'Scripts\pythonw.exe'
    $script:venv = $venv; $script:vpy = $vpy; $script:vpyw = $vpyw
    # un entorno a medias de un intento anterior (sin pythonw.exe, sin pip o con otro Python) se rehace solo
    $venvOk = $false
    if (Test-Path $vpyw) {
        $r = Run-Native $vpy @('-c', ("import pip, sys; assert '%d.%d' % sys.version_info[:2] == '" + $PyVer + "'"))
        if ($r.rc -eq 0) { $venvOk = $true } else { Say 'entorno anterior incompleto: se rehace' }
    }
    if (-not $venvOk -and (Test-Path $venv)) { Remove-Item -LiteralPath $venv -Recurse -Force -ErrorAction SilentlyContinue }
    if (-not $venvOk) {
        # --seed: que incluya pip, para que el programa pueda instalar extras por su cuenta si lo necesita
        $r = Run-Native $uv @('venv', '--seed', '--python', $py, $venv)
        $r.out | ForEach-Object { Say $_ }
        if ($r.rc -ne 0 -or -not (Test-Path $vpyw)) { Say (Tail $r); throw ('no se pudo crear el entorno de Python: ' + (Tail $r)) }
    } else {
        Say 'el entorno ya estaba'
    }
    function Install-Pkgs([string[]]$pkgs, [switch]$Reinstall) {
        $extra = if ($Reinstall) { @('--reinstall') } else { @('--upgrade') }
        $r = Run-Native $uv (@('pip', 'install', '--python', $vpy) + $extra + $pkgs)
        if ($r.rc -ne 0) {
            Say ('uv: ' + (Tail $r 6))
            # plan B: el pip del propio entorno
            $px = if ($Reinstall) { @('--force-reinstall') } else { @('--upgrade') }
            $r = Run-Native $vpy (@('-m', 'pip', 'install', '--disable-pip-version-check', '--no-cache-dir', '-q') + $px + $pkgs)
        }
        if ($r.rc -ne 0 -and (($r.out -join ' ') -match 'No space left|Errno 28|espacio en disco|not enough space')) {
            Problem ('El disco se ha llenado mientras se instalaba.' + "`n`n" + 'Libera espacio (vacia la Papelera, borra descargas o programas que no uses) y pulsa Reintentar: seguira donde se quedo.')
        }
        return $r
    }
    if ($Required.Count -gt 0) {
        Say ('librerias: ' + ($Required -join ', '))
        Ui-Busy 'Instalando (3 de 4)... es lo que mas tarda: unos minutos'
        $r = Install-Pkgs $Required
        if ($r.rc -ne 0) { Say (Tail $r 8); throw ('fallo al instalar las librerias (' + ($Required -join ', ') + '): ' + (Tail $r)) }
    }
    foreach ($o in $Optional) {
        $r = Install-Pkgs @($o.pkg)
        if ($r.rc -ne 0) { Say ('no se pudo instalar ' + $o.pkg + ' (opcional; ' + $o.why + '): ' + (Tail $r 2)) }
    }
    # librerias a medias de un intento anterior: se reinstalan las que tengan archivos de menos
    $rotos = Test-Libs $vpy
    if ($rotos) {
        Say ('librerias incompletas: ' + $rotos + ' (se reinstalan)')
        Ui-Busy 'Reparando lo que quedo a medias la otra vez...'
        $r = Install-Pkgs ($rotos -split ' ') -Reinstall
        if ($r.rc -ne 0) { Say ('no se pudieron reinstalar: ' + (Tail $r 6)) }
        $rotos = Test-Libs $vpy
        if ($rotos) { Say ('aviso: siguen faltando archivos de ' + $rotos + ' (decide la comprobacion final)') } else { Say 'librerias reparadas' }
    }
    Ui-Progress 80 'Instalando (3 de 4)...'
    foreach ($x in $Extras) {
        $dstDir = Join-Path $Prog $x.to
        $missing = @($x.extract | Where-Object { -not (Test-Path (Join-Path $dstDir $_)) })
        if ($missing.Count -eq 0) { Say ($x.label + ': ya estaba'); continue }
        Say ('descargando ' + $x.label + '...')
        $ext = if ($x.url -match '\.zip($|\?)') { '.zip' } else { '.tar.gz' }
        $arc = Join-Path $Root ('extra' + $ext)
        try {
            Get-File $x.url $arc 600
            $got = Expand-Picked $arc $x.extract $dstDir
            Remove-Item $arc -Force -ErrorAction SilentlyContinue
            if ($got.Count -lt $x.extract.Count) { throw ('faltan en el archivo descargado: ' + ((@($x.extract | Where-Object { $got -notcontains $_ })) -join ', ')) }
        } catch [PyiCancel] { throw } catch [PyiProblem] { throw } catch {
            $msg = $x.label + ': ' + $_.Exception.Message + '. Puedes bajarlo tu mismo de ' + $x.url + ' y copiar ' + ($x.extract -join ', ') + ' a "' + $dstDir + '"; luego vuelve a ejecutar el instalador.'
            if ($x.required) { throw $msg } else { Say ('aviso: ' + $msg) }
        }
    }
    if ($PostInstall) {
        Say 'paso propio del programa...'
        $r = Run-Native $vpy @('-u', (Join-Path $Prog $PostInstall), $Prog)
        $r.out | ForEach-Object { Say $_ }
        if ($r.rc -ne 0) { throw ('el paso propio del programa (' + $PostInstall + ') fallo') }
    }

    # --- 5) accesos directos, "Aplicaciones instaladas", desinstalador y comprobacion -------------------------------
    Step 5 'Terminando: accesos directos y desinstalador'
    Ui-Progress 88 'Terminando (4 de 4)...'
    $icoPath = Join-Path $Prog 'icon.ico'
    $hasIcoFile = Test-Path $icoPath
    $target = if ($Gui) { $vpyw } else { $vpy }
    $script:target = $target
    # un lanzador propio del programa (lo deja su paso propio): deja un registro del arranque y avisa si no se abre
    $script:runFile = $Entry
    if ($Launcher -and (Test-Path -LiteralPath (Join-Path $Prog $Launcher))) { $script:runFile = $Launcher; Say ('se abre con ' + $Launcher) }
    $dirs = @([Environment]::GetFolderPath('Programs'))
    if ($Desktop) { $dirs += [Environment]::GetFolderPath('Desktop') }
    $sh = New-Object -ComObject WScript.Shell
    foreach ($dir in $dirs) {
        $s = $sh.CreateShortcut((Join-Path $dir ($LinkName + '.lnk')))
        $s.TargetPath = $target
        $s.Arguments = '"' + $script:runFile + '"'
        $s.WorkingDirectory = $Prog
        $s.Description = $Description
        if ($hasIcoFile) { $s.IconLocation = $icoPath + ',0' }
        $s.Save()
    }

    # tipos de archivo: el programa aparece en "Abrir con" (con su nombre e icono) y, si ningun otro
    # programa abre ese tipo, queda como el de siempre (doble clic). Si ya hay otro elegido, Windows no
    # deja cambiarlo por su cuenta: se explica al final como hacerlo.
    $script:needChoice = @()
    foreach ($a in $Assoc) {
        try {
            $pk = 'HKCU:\Software\Classes\' + $a.progid
            New-Item -Path ($pk + '\shell\open\command') -Force | Out-Null
            Set-ItemProperty -Path $pk -Name '(default)' -Value $a.desc
            Set-ItemProperty -Path ($pk + '\shell\open') -Name 'FriendlyAppName' -Value $AppName
            Set-ItemProperty -Path ($pk + '\shell\open\command') -Name '(default)' -Value ('"' + $target + '" "' + (Join-Path $Prog $Entry) + '" "%1"')
            if ($hasIcoFile) {
                New-Item -Path ($pk + '\DefaultIcon') -Force | Out-Null
                Set-ItemProperty -Path ($pk + '\DefaultIcon') -Name '(default)' -Value ($icoPath + ',0')
            }
            foreach ($e in $a.exts) {
                $ek = 'HKCU:\Software\Classes\' + $e
                New-Item -Path ($ek + '\OpenWithProgids') -Force | Out-Null
                New-ItemProperty -Path ($ek + '\OpenWithProgids') -Name $a.progid -Value ([byte[]]@()) -PropertyType None -Force | Out-Null
                $cur = $null
                try { $cur = (Get-Item -LiteralPath ('Registry::HKEY_CLASSES_ROOT\' + $e) -ErrorAction Stop).GetValue('') } catch { }
                $uc = $null
                try { $uc = (Get-ItemProperty -LiteralPath ('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\' + $e + '\UserChoice') -ErrorAction Stop).ProgId } catch { }
                if ((-not $cur -or $cur -eq $a.progid) -and (-not $uc -or $uc -eq $a.progid)) {
                    Set-ItemProperty -Path $ek -Name '(default)' -Value $a.progid
                } elseif ($uc -ne $a.progid) {
                    $script:needChoice += $e
                }
            }
        } catch { Say ('no se pudo asociar ' + ($a.exts -join ', ') + ': ' + $_.Exception.Message) }
    }
    if ($Assoc.Count -gt 0) {
        try {
            $sig = '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int e, int f, IntPtr a, IntPtr b);'
            (Add-Type -MemberDefinition $sig -Name ShN -Namespace Pyi -PassThru)::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
        } catch { }
        Say ('tipos de archivo: ' + ((@($Assoc | ForEach-Object { $_.exts }) | ForEach-Object { $_ }) -join ', '))
    }

    # datos de la instalacion, por si el programa los necesita (actualizarse, saber de donde vino...)
    $info = [ordered]@{ id = $AppId; name = $AppName; version = $script:version; base_url = $Base; python = $py; venv = $venv; program_dir = $Prog; data_dir = $Root; installer = 'py-installer ' + $PyiVersion; installed_at = (Get-Date).ToString('s') }
    [IO.File]::WriteAllText((Join-Path $Prog 'install_info.json'), ($info | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))

    # desinstalador (se guarda en $Root, no en $Prog: tiene que seguir ahi aunque se borren los datos)
    $un = @'
# uso: uninstall.ps1 [-Si] [-BorrarDatos]   (-Si: sin preguntar; sin -BorrarDatos se conservan tus datos)
param([switch]$Si, [switch]$BorrarDatos)
Add-Type -AssemblyName System.Windows.Forms
$name = '__NAME__'
$keep = @(__KEEP__)
$d = if ($BorrarDatos -or $keep.Count -eq 0) { 'Yes' } else { 'No' }
if (-not $Si) {
    $r = [Windows.Forms.MessageBox]::Show("¿Desinstalar $name?", $name, 'YesNo', 'Question')
    if ($r -ne 'Yes') { exit 0 }
    if ($keep.Count -gt 0 -and -not $BorrarDatos) { $d = [Windows.Forms.MessageBox]::Show("¿Borrar tambien tus datos y ajustes?`n`nSi dices que no, se conservan por si vuelves a instalarlo.", $name, 'YesNo', 'Question') }
}
try {
    $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    $main = @($all | Where-Object { $_.ProcessId -ne $PID -and (($_.CommandLine -and $_.Name -like 'python*' -and $_.CommandLine -like '__PROCPAT__') -or ($_.ExecutablePath -and $_.ExecutablePath -like '__PROGPAT__')) })
    $ids = @($main | ForEach-Object { $_.ProcessId })
    @($main) + @($all | Where-Object { $ids -contains $_.ParentProcessId }) | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
} catch { }
Start-Sleep -Milliseconds 800
foreach ($k in @('Programs', 'Desktop')) { try { Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath($k)) '__LINK__.lnk') -Force -ErrorAction SilentlyContinue } catch { } }
if (Test-Path '__PROG__') {
    if ($d -eq 'Yes') {
        Remove-Item -LiteralPath '__PROG__' -Recurse -Force -ErrorAction SilentlyContinue
    } else {
        Get-ChildItem -LiteralPath '__PROG__' -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notin $keep } |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
Remove-Item -Path '__REGKEY__' -Recurse -Force -ErrorAction SilentlyContinue
__ASSOC_UNDO__
Start-Process -WindowStyle Hidden -FilePath cmd.exe -ArgumentList '/c ping -n 4 127.0.0.1 >nul & rmdir /s /q "__ROOT__"'
if ($Si) { Write-Host "$name se ha desinstalado." } else { [void][Windows.Forms.MessageBox]::Show("$name se ha desinstalado.", $name, 'OK', 'Information') }
'@
    $q = { param($s) "'" + ([string]$s).Replace("'", "''") + "'" }
    $procPat = '*' + [Management.Automation.WildcardPattern]::Escape($Prog) + '*' + [Management.Automation.WildcardPattern]::Escape($Entry) + '*'
    $progPat = [Management.Automation.WildcardPattern]::Escape($Prog) + '\*'
    $keepList = (@($Keep) | ForEach-Object { & $q $_ }) -join ', '
    $sq = { param($s) ([string]$s).Replace("'", "''") }
    $undo = @()
    foreach ($a in $Assoc) {
        $p = & $sq $a.progid
        $undo += "Remove-Item -LiteralPath 'HKCU:\Software\Classes\$p' -Recurse -Force -ErrorAction SilentlyContinue"
        foreach ($e in $a.exts) {
            $k = 'HKCU:\Software\Classes\' + (& $sq $e)
            $undo += "Remove-ItemProperty -LiteralPath '$k\OpenWithProgids' -Name '$p' -ErrorAction SilentlyContinue"
            # el valor predeterminado se borra con .NET (Remove-ItemProperty '(default)' no lo quita en PowerShell 5.1)
            $sub = 'Software\Classes\' + (& $sq $e)
            $undo += "try { `$rk = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('$sub', `$true); if (`$rk) { if (`$rk.GetValue('') -eq '$p') { `$rk.DeleteValue('', `$false) }; `$rk.Close() } } catch { }"
        }
    }
    $un = $un.Replace('__ASSOC_UNDO__', ($undo -join "`r`n"))
    $un = $un.Replace('__NAME__', (& $sq $AppName)).Replace('__KEEP__', $keepList).Replace('__PROCPAT__', (& $sq $procPat)).Replace('__PROGPAT__', (& $sq $progPat)).Replace('__LINK__', (& $sq $LinkName)).Replace('__PROG__', (& $sq $Prog)).Replace('__REGKEY__', (& $sq $RegKey)).Replace('__ROOT__', $Root)
    [IO.File]::WriteAllText((Join-Path $Root 'uninstall.ps1'), $un, (New-Object Text.UTF8Encoding $true))

    New-Item -Path $RegKey -Force | Out-Null
    $vals = @{
        DisplayName     = $AppName
        DisplayVersion  = $script:version
        Publisher       = $Publisher
        InstallLocation = $Prog
        UninstallString = ('powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $Root 'uninstall.ps1') + '"')
        URLInfoAbout    = $Base
    }
    if ($hasIcoFile) { $vals['DisplayIcon'] = $icoPath }
    foreach ($k in $vals.Keys) { New-ItemProperty -Path $RegKey -Name $k -Value $vals[$k] -PropertyType String -Force | Out-Null }
    New-ItemProperty -Path $RegKey -Name NoModify -Value 1 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $RegKey -Name NoRepair -Value 1 -PropertyType DWord -Force | Out-Null

    Remove-Item -Recurse -Force $Stage -ErrorAction SilentlyContinue

    # comprobacion final de verdad: ¿cargan las librerias que usa el programa?
    if ($CheckCode) {
        Say 'comprobando que las librerias cargan...'
        Ui-Progress 95 'Terminando (4 de 4)...'
        foreach ($k in $CheckEnv.Keys) { Set-Item -Path ('Env:' + $k) -Value $CheckEnv[$k] }
        $r = Run-Native $vpy @('-c', ($CheckCode + "`nprint('PYI_OK')"))
        foreach ($k in $CheckEnv.Keys) { Remove-Item -Path ('Env:' + $k) -ErrorAction SilentlyContinue }
        $smoke = $r.out -join "`n"
        if ($r.rc -ne 0 -or $smoke -notmatch 'PYI_OK') {
            Say $smoke
            if ($smoke -match 'DLL load failed') {
                Problem ('A este ordenador le falta un componente de Windows: "Microsoft Visual C++ Redistributable".' + "`n`n" + 'Instalalo desde https://aka.ms/vs/17/release/vc_redist.x64.exe y pulsa Reintentar.')
            }
            throw ('las librerias no cargan: ' + (Tail $r 6))
        }
        Say 'librerias correctas'
    }
    Remove-Item -Recurse -Force (Join-Path $Root 'uv-cache') -ErrorAction SilentlyContinue    # las descargas ya no hacen falta: espacio libre
    # la de versiones anteriores (en "cache", que puede ser la cache del propio programa: solo si es de uv)
    if (Test-Path (Join-Path $Root 'cache\CACHEDIR.TAG')) { Remove-Item -Recurse -Force (Join-Path $Root 'cache') -ErrorAction SilentlyContinue }
}

# =============================================================================================
# Arranque: ventana, codigo (si lo hay), requisitos e instalacion; con "Reintentar" se vuelve a empezar
# =============================================================================================
$exitCode = 0
$script:UI = New-Ui
$gui = [bool]$script:UI
$Codigo = ''
try {
    Write-Host ''
    Write-Host '  ==============================' -ForegroundColor Yellow
    Write-Host ('        ' + $Title)             -ForegroundColor Yellow
    Write-Host '  ==============================' -ForegroundColor Yellow
    Say ('registro de esta instalacion: ' + $LogFile + ' | py-installer ' + $PyiVersion)
    $intro = 'Se instala solo para ti, sin permisos de administrador ni nada mas. Tarda unos minutos.'
    if ($VarName) {
        # el codigo puede venir ya puesto: la tienda entrega este mismo archivo con un  set "<PREFIJO>_CODIGO=..."  arriba
        $info = if (-not $VarCode) { $intro } elseif (EnvOpt 'CODIGO') { 'Tu codigo de compra ya esta puesto. Pulsa Instalar.' } else { 'Escribe tu codigo de compra (empieza por ' + $CodePrefix + '-) y pulsa Instalar.' }
        if ($VarInfo) { $info = $VarInfo }
        Ui-Screen $(if ($VarHead) { $VarHead } else { 'Vamos a poner ' + $VarA + ' en tu escritorio' }) $info 'Instalar' 'Cancelar'
        if ($gui -and $VarCode) {
            $script:UI.Info.Height = 70
            $script:UI.Code.Visible = $true
            if (EnvOpt 'CODIGO') { $script:UI.Code.Text = (EnvOpt 'CODIGO') }
            $script:UI.Code.Focus() | Out-Null
        }
    } else {
        Ui-Screen ('Vamos a instalar ' + $AppName) $intro 'Instalar' 'Cancelar'
    }
    Ui-Image $Image
    Ui-Image $Logo 'Logo'
    Ui-Shot
    # el codigo, antes de nada (para no esperar minutos y descubrir al final que estaba mal escrito)
    while ($true) {
        $a = Wait-Action
        if ($a -ne 'ok') { throw [PyiCancel]::new() }
        if (-not $VarCode) { break }          # sin variante, o una variante sin codigo (un regalo)
        $txt = if ($gui) { $script:UI.Code.Text } elseif (EnvOpt 'CODIGO') { EnvOpt 'CODIGO' } else { Read-Host ('  Codigo de compra de ' + $VarName) }
        $Codigo = Test-Codigo $txt
        if ($Codigo) { break }
        $msg = if ($txt.Trim()) { 'Ese codigo no esta bien escrito: revisalo (la O vale como cero, y la I o la L como uno).' } else { 'Escribe el codigo.' }
        if ($gui -and -not $script:Auto) { $script:UI.CodeErr.Text = $msg; continue }
        Problem $msg $false
    }
    if ($Codigo) { Say ('codigo: ' + $Codigo.Substring(0, [math]::Min($Codigo.Length, $CodePrefix.Length + 5)) + '...') }
    if ($gui) { $script:UI.Code.Visible = $false; $script:UI.CodeErr.Text = ''; $script:UI.Info.Height = 136; $script:UI.More.Visible = $true }
    while ($true) {
        try {
            $script:Busy = $true
            Ui-Screen ($(if ($VarName) { 'Poniendo ' + $VarA + ' en tu escritorio' } else { 'Instalando ' + $AppName })) 'Puedes seguir usando el ordenador mientras tanto.' '' 'Cancelar'
            Ui-Progress 2 'Comprobando el ordenador...'
            Test-Requisitos
            Install-All
            $script:Busy = $false
            break
        } catch [PyiCancel] {
            throw
        } catch [PyiProblem] {
            $script:Busy = $false
            $p = $_.Exception
            Write-Host ('  NO SE PUEDE: ' + $p.Message) -ForegroundColor Red
            if (-not $gui) { throw }
            $script:UI.Bar.Visible = $false; $script:UI.Status.Text = ''
            if ($p.Retry) { Ui-Screen 'Hay que arreglar una cosa' $p.Message 'Reintentar' 'Cerrar' } else { Ui-Screen 'No se puede instalar aqui' $p.Message '' 'Cerrar' }
            if ($script:Auto) { throw }
            if ((Wait-Action) -ne 'ok') { $exitCode = 3; break }
        } catch {
            $script:Busy = $false
            $err = $_
            Write-Host ('  ERROR: ' + $err.Exception.Message) -ForegroundColor Red
            Write-Host ('  ' + $err.ScriptStackTrace) -ForegroundColor DarkGray
            if (-not $gui) { throw }
            $script:UI.Bar.Visible = $false; $script:UI.Status.Text = ''
            Ui-Screen 'No se ha podido terminar' ('Algo ha fallado a medio camino. Pulsa Reintentar: seguira donde se quedo.' + "`n`n" + 'Si vuelve a pasar, pulsa "Ver detalles" y envia ese texto a quien te paso el programa.') 'Reintentar' 'Cerrar'
            if ($script:Auto) { throw }
            if ((Wait-Action) -ne 'ok') { $exitCode = 3; break }
        }
    }
    if ($exitCode -eq 0) {
        Write-Host ''
        Write-Host ('  Listo. ' + $AppName + ' esta instalado.') -ForegroundColor Green
        $launch = -not (EnvOpt 'NO_LAUNCH')
        $largs = @('"' + $script:runFile + '"')
        foreach ($x in $LaunchArgs) { $largs += (Quote-Arg ([string]$x).Replace('{code}', $Codigo)) }
        if ($Codigo) { Say ('al abrir: ' + (($largs -join ' ') -replace [regex]::Escape($Codigo), ($CodePrefix + '-...'))) }
        elseif ($VarName) { Say ('al abrir: ' + ($largs -join ' ')) }
        if ($launch) { Start-Process -FilePath $script:target -ArgumentList ($largs -join ' ') -WorkingDirectory $Prog }
        $where = if ($Desktop) { 'en el menu Inicio y en el escritorio' } else { 'en el menu Inicio' }
        $done = if ($VarDone) { $VarDone } elseif ($VarName) { $VarName + ' aparecera en tu escritorio en unos segundos. Para moverlo, arrastralo.' } else { $AppName + ' se esta abriendo. Lo tienes ' + $where + '.' }
        if (-not $launch) { $done = $AppName + ' esta instalado. Lo tienes ' + $where + '.' }
        if ($script:needChoice.Count -gt 0) { $done += "`n`n" + 'Para abrir siempre los ' + ($script:needChoice -join ', ') + ' con ' + $AppName + ': clic derecho en uno > Abrir con > Elegir otra aplicacion > ' + $AppName + ' > "Usar siempre esta aplicacion".' }
        Write-Host ('  ' + $done)
        if ($gui) {
            Ui-Progress 100 ''
            $script:UI.Status.Text = ''
            Ui-Screen 'Listo!' $done 'Cerrar' ''
            if (-not $script:Auto) { [void](Wait-Action) }
        }
    }
}
catch [PyiCancel] {
    Write-Host '  instalacion cancelada'
    $exitCode = $(if ($gui) { 3 } else { 1 })
}
catch {
    Write-Host ''
    Write-Host ('  ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    Write-Host ('  ' + $_.ScriptStackTrace) -ForegroundColor DarkGray
    if (-not $gui) { Show-Box ("No se pudo completar la instalacion:`n`n" + $_.Exception.Message + "`n`nPuedes volver a ejecutar el instalador: continuara donde lo dejo.`n`nRegistro: " + $LogFile) 'Error' }
    $exitCode = $(if ($gui) { 3 } else { 1 })
}
finally {
    try { if ($script:UI) { $script:Busy = $false; $script:UI.Form.Close() } } catch { }
    try { if ($script:Mutex) { $script:Mutex.ReleaseMutex() } } catch { }
}
try { Stop-Transcript | Out-Null } catch { }
exit $exitCode
