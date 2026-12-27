# Panóptico 3.1.1. Comandos y pantalla.
# Windows PowerShell 5.1 y PowerShell 7.
# hiber1, hiber2, hiber3, reversahiber, purga y purgap simulan. Aplican con -Ejecutar.
# ram1 y ram2 se ejecutan directo. ram2 no cierra nada. ram3 pide confirmación.
# CFCA

# Reviso la doble carga antes de importar: Import-Module -Force reinicia el módulo.
if ($global:PanopticoEnv -and $global:PanopticoEnv.Loaded) {
    Write-Warning "Panóptico ya está cargado. Para recargar tras editar: `$global:PanopticoEnv = `$null; . `$PROFILE"
    return
}

# Núcleo
$corePath = Join-Path $PSScriptRoot 'Panoptico_Core.psm1'
if (-not (Test-Path -LiteralPath $corePath)) {
    Write-Warning "Panoptico: no encuentro el núcleo en $corePath"
    return
}
Import-Module $corePath -Force

# Configuración
try {
    $Config = Initialize-PanopticoConfig -Path (Join-Path $PSScriptRoot 'config.json')
}
catch {
    Write-Error "Panoptico: falló la carga de configuración. $($_.Exception.Message)"
    return
}

$global:PanopticoEnv = @{
    IsAdmin = $(try { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { $false })
    Version = '3.1.1'
    Loaded  = $true
}

function Test-PanAdmin {
    if (-not $global:PanopticoEnv.IsAdmin) {
        Write-Warning 'Requiere PowerShell como Administrador.'
        return $false
    }
    return $true
}

function Write-PanAvisoSimulacion {
    param([string]$Comando)
    Write-Host "`n   Simulación: no se cambió nada. Para aplicar: $Comando -Ejecutar" -ForegroundColor Yellow
}

# Memoria

function Write-PanMemoria {
    param($Res)
    if ($null -ne $Res.LibreAntesMB -and $null -ne $Res.LibreDespuesMB) {
        Write-Host "   Memoria libre: antes $($Res.LibreAntesMB) MB, después $($Res.LibreDespuesMB) MB" -ForegroundColor Green
    }
}

function Write-PanErrores {
    param($Res)
    foreach ($e in @($Res.Errores)) { Write-Host "   [x] No se pudo cerrar $e" -ForegroundColor Red }
}

function ram1 {
    Write-Host "`nram1. Cierre de procesos de fondo (Ram1_Targets)..." -ForegroundColor Cyan
    $res = Invoke-MemoryOptimization -Level 1
    if ($res.Killed) { Write-Host "   Cerrados: $($res.Killed -join ', ')" -ForegroundColor DarkGray }
    elseif (-not $res.Errores) { Write-Host "   Ninguno de la lista estaba corriendo." -ForegroundColor DarkGray }
    Write-PanErrores $res
    Write-Host "   Working set de procesos cerrados: $($res.CerradoMB) MB" -ForegroundColor Green
    Write-PanMemoria $res
}

function ram2 {
    if (-not (Test-PanAdmin)) { return }
    Write-Host "`nram2. Recorte de working set (sin cerrar apps)..." -ForegroundColor Cyan
    $res = Invoke-MemoryOptimization -Level 2
    Write-Host "   Procesos recortados: $($res.Recortados)" -ForegroundColor DarkGray
    Write-Host "   Working set movido a espera/paginación: $($res.FreedMB) MB" -ForegroundColor Green
    Write-PanMemoria $res
    # La cifra no es memoria ganada; las apps la recargan del disco al usarse.
    Write-Host "   Nota: las apps recargan esas páginas al usarse. Útil antes de una carga pesada, no como rutina." -ForegroundColor DarkGray
}

function ram3 {
    if (-not (Test-PanAdmin)) { return }
    Write-Host "`nram3. Cierre de aplicaciones y recorte..." -ForegroundColor Magenta

    # Muestro todo lo que se cerrará, también lo de fondo, y confirmo si hay algo.
    $fondo = @(Get-ProcesosDeFondo | Group-Object Nombre)
    $objetivos = @(Get-Ram3Objetivos)
    if ($fondo.Count + $objetivos.Count -gt 0) {
        Write-Host "`nSe cerrarán (la lista VIP queda fuera):" -ForegroundColor Yellow
        foreach ($g in $fondo) {
            $mb = [math]::Round(($g.Group | Measure-Object -Property Bytes -Sum).Sum / 1MB, 1)
            Write-Host ("    - {0,-18} {1,3} proceso(s)  {2,8} MB  (fondo)" -f $g.Name, $g.Count, $mb) -ForegroundColor Yellow
        }
        foreach ($o in $objetivos) {
            Write-Host ("    - {0,-18} {1,3} proceso(s)  {2,8} MB" -f $o.Nombre, $o.Procesos, $o.MB) -ForegroundColor Yellow
        }
        $confirm = Read-Host "`n¿Autoriza el cierre? Se pierde lo no guardado en esas apps (s/N)"
        if ($confirm -notmatch '^[sS]') {
            Write-Host "   Cancelado. Para recortar sin cerrar nada use 'ram2'." -ForegroundColor DarkGray
            return
        }
    }
    else {
        Write-Host "   No hay nada que cerrar; solo recorto." -ForegroundColor DarkGray
    }

    $res = Invoke-MemoryOptimization -Level 3
    if ($res.Killed) { Write-Host "   Cerrados: $($res.Killed -join ', ')" -ForegroundColor DarkGray }
    Write-PanErrores $res
    Write-Host "   Procesos recortados: $($res.Recortados)" -ForegroundColor DarkGray
    Write-Host "   Reducción de working set: $($res.FreedMB) MB" -ForegroundColor Green
    Write-PanMemoria $res
}

# Servicios

function Invoke-HibernationPhase {
    param($PhaseName, $TargetList, [switch]$Ejecutar, [string]$Comando)

    if ($Ejecutar -and -not (Test-PanAdmin)) { return }
    $modo = if ($Ejecutar) { 'ejecución' } else { 'simulación' }
    Write-Host "`n$PhaseName ($modo)" -ForegroundColor Yellow

    foreach ($item in @($TargetList)) {
        if (-not $item) { continue }
        $res = Invoke-ServiceAction -Target $item -Action Hibernate -Ejecutar:$Ejecutar
        switch ($res.Status) {
            'Success'   { Write-Host "   [ok] $($item.Name): $($res.Message)" -ForegroundColor Green }
            'Simulated' { Write-Host "   [~] $($item.Name): $($res.Message)" -ForegroundColor Cyan }
            'Skipped'   { Write-Host "   [-] $($item.Name): $($res.Message)" -ForegroundColor DarkGray }
            default     { Write-Host "   [x] $($item.Name): $($res.Message)" -ForegroundColor Red }
        }
    }
    if (-not $Ejecutar) { Write-PanAvisoSimulacion $Comando }
}

function hiber1 { param([switch]$Ejecutar) Invoke-HibernationPhase 'Telemetría' $Config.Hibernation.Level1_Telemetry -Ejecutar:$Ejecutar -Comando 'hiber1' }
function hiber2 { param([switch]$Ejecutar) Invoke-HibernationPhase 'Auxiliar (OEM)' $Config.Hibernation.Level2_Auxiliary -Ejecutar:$Ejecutar -Comando 'hiber2' }
function hiber3 { param([switch]$Ejecutar) Invoke-HibernationPhase 'Modo enfoque' $Config.Hibernation.Level3_DeepWork -Ejecutar:$Ejecutar -Comando 'hiber3' }

function reversahiber {
    param(
        [switch]$Ejecutar,
        [switch]$Fabrica,
        [string[]]$Nombre
    )

    if ($Ejecutar -and -not (Test-PanAdmin)) { return }
    $modo = if ($Ejecutar) { 'ejecución' } else { 'simulación' }
    Write-Host "`nRestauración de servicios ($modo)" -ForegroundColor Cyan

    $plan = @(Restore-PanopticoSnapshot -Ejecutar:$Ejecutar -Fabrica:$Fabrica -Nombre $Nombre)

    if ($plan.Count -eq 0) {
        Write-Host '   No hay nada que restaurar.' -ForegroundColor DarkGray
        if (-not $Fabrica) {
            Write-Host "   Si hay servicios apagados por versiones anteriores, pruebe: reversahiber -Fabrica" -ForegroundColor DarkGray
        }
        return
    }

    foreach ($p in $plan) {
        $color = switch ($p.Status) { 'Success' { 'Green' } 'Simulated' { 'Cyan' } default { 'Red' } }
        $marca = switch ($p.Status) { 'Success' { '[ok]' } 'Simulated' { '[~]' } default { '[x]' } }
        Write-Host ("   {0} {1,-28} {2,-9} {3}" -f $marca, $p.Nombre, $p.Origen, $p.Message) -ForegroundColor $color
    }

    if (-not $Ejecutar) {
        $sufijo = ''
        if ($Fabrica) { $sufijo += ' -Fabrica' }
        if ($Nombre) { $sufijo += " -Nombre $($Nombre -join ',')" }
        Write-PanAvisoSimulacion "reversahiber$sufijo"
    }
    else {
        $ok = @($plan | Where-Object Status -eq 'Success').Count
        Write-Host "`n   Restaurados: $ok de $($plan.Count). Registro: panoptico_cambios.csv" -ForegroundColor Cyan
    }
}

function panestado {
    # Solo lectura: lo que Panóptico gestiona, cómo está hoy y cómo viene de fábrica.
    Write-Host "`nServicios gestionados por Panóptico" -ForegroundColor Cyan
    # Paso la tabla a texto: un Format-Table dentro de una función a veces no se pinta si la consola ya mostró otra cosa.
    Get-PanopticoServicios | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    Write-Host "   Actual 'disabled' sin Snapshot = apagado por una versión anterior. Se recupera con: reversahiber -Fabrica" -ForegroundColor DarkGray
}

# Monitor

function top {
    Clear-Host

    Write-Host "`nPanóptico $($global:PanopticoEnv.Version) - Monitor de recursos" -ForegroundColor Cyan

    $os = Get-CimInstance Win32_OperatingSystem
    $freeGB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
    $usedGB = [math]::Round($totalGB - $freeGB, 2)
    $freePercent = [math]::Round(($freeGB / $totalGB) * 100, 1)

    $barLength = 10
    $filledBars = [math]::Floor(($usedGB / $totalGB) * $barLength)
    $emptyBars = $barLength - $filledBars
    $ramBar = ("#" * $filledBars) + ("-" * $emptyBars)

    Write-Host "`nMemoria" -ForegroundColor Yellow
    Write-Host "  Total      " -NoNewline -ForegroundColor Gray
    Write-Host "$totalGB GB" -ForegroundColor White
    Write-Host "  En uso     " -NoNewline -ForegroundColor Gray
    Write-Host "$usedGB GB" -ForegroundColor White
    Write-Host "  Libre      " -NoNewline -ForegroundColor Gray
    Write-Host "$freeGB GB ($freePercent%)" -ForegroundColor Green
    Write-Host "  Uso        [" -NoNewline -ForegroundColor Gray
    Write-Host "$ramBar" -NoNewline -ForegroundColor $(if ($freePercent -lt 20) { "Red" } elseif ($freePercent -lt 40) { "Yellow" } else { "Green" })
    Write-Host "]" -ForegroundColor Gray

    Write-Host "`nProcesos con más memoria" -ForegroundColor Cyan

    $topProcs = Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 5
    foreach ($proc in $topProcs) {
        $name = $proc.ProcessName.PadRight(30).Substring(0, 30)
        $ramMB = [math]::Round($proc.WorkingSet64 / 1MB, 1)
        Write-Host "  $name" -NoNewline -ForegroundColor Gray
        Write-Host ("{0,8} MB" -f $ramMB) -ForegroundColor White
    }

    Write-Host "`nGPU" -ForegroundColor Yellow
    $gpuDetected = $false

    if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
        try {
            $nvsmiRaw = & nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu,name --format=csv,noheader,nounits 2>&1
            $validLines = $nvsmiRaw | Where-Object {
                $_ -is [string] -and
                $_ -notmatch '^(ERROR|Failed|Unable|\s*$)' -and
                $_ -match '^\d+\s*,.*\d+\s*,.*\d+\s*,.*\d+'
            }
            foreach ($line in $validLines) {
                $parts = $line -split ',' | ForEach-Object { $_.Trim() }
                if ($parts.Count -ge 5) {
                    $u = $parts[0] -as [int]
                    $mU = $parts[1] -as [int]
                    $mT = $parts[2] -as [int]
                    $t = $parts[3] -as [int]
                    $name = $parts[4..($parts.Count - 1)] -join ','
                    if ($null -ne $mT -and $mT -gt 0) {
                        $pct = [math]::Round(($mU / $mT) * 100, 1)
                        $tempColor = if ($t -gt 75) { "Red" } elseif ($t -gt 65) { "Yellow" } else { "Green" }
                        Write-Host "  Modelo     " -NoNewline -ForegroundColor Gray
                        Write-Host "$name" -ForegroundColor Cyan
                        if ($null -ne $u -and $u -ge 0) {
                            Write-Host "  Núcleo     " -NoNewline -ForegroundColor Gray
                            $coreColor = if ($u -gt 80) { "Red" } elseif ($u -gt 50) { "Yellow" } else { "Green" }
                            Write-Host "$u%" -ForegroundColor $coreColor
                        }
                        Write-Host "  VRAM       " -NoNewline -ForegroundColor Gray
                        Write-Host "$mU / $mT MB ($pct%)" -ForegroundColor White
                        Write-Host "  Temp.      " -NoNewline -ForegroundColor Gray
                        if ($t -gt 0) { Write-Host "$t°C" -ForegroundColor $tempColor }
                        else { Write-Host "N/A" -ForegroundColor DarkGray }
                        $gpuDetected = $true
                    }
                }
            }
        }
        catch { }
    }

    if (-not $gpuDetected) {
        try {
            $gpu = Get-CimInstance Win32_VideoController -ErrorAction Stop |
            Where-Object { $_.Name -notmatch "Remote|Virtual|Basic" } |
            Select-Object -First 1
            if ($gpu) {
                $vramGB = if ($gpu.AdapterRAM -gt 0) { [math]::Round($gpu.AdapterRAM / 1GB, 1) } else { "N/A" }
                Write-Host "  Fabricante " -NoNewline -ForegroundColor Gray
                Write-Host "$($gpu.Name)" -ForegroundColor Cyan
                Write-Host "  VRAM       " -NoNewline -ForegroundColor Gray
                Write-Host "$vramGB GB" -ForegroundColor White
                Write-Host "  Driver     " -NoNewline -ForegroundColor Gray
                Write-Host "$($gpu.DriverVersion)" -ForegroundColor DarkGray
                $gpuDetected = $true
            }
        }
        catch { }
    }

    if (-not $gpuDetected) {
        Write-Host "  Estado     " -NoNewline -ForegroundColor Gray
        Write-Host "GPU no detectada o drivers incompatibles" -ForegroundColor Red
    }
}

function pan {
    Clear-Host
    Write-Host "`nPanóptico $($global:PanopticoEnv.Version) - Comandos" -ForegroundColor Cyan

    Write-Host "`nMemoria" -ForegroundColor Yellow
    Write-Host "  ram1          Cierra procesos de fondo" -ForegroundColor Gray
    Write-Host "  ram2          Recorta working set (Admin)" -ForegroundColor Gray
    Write-Host "  ram3          Cierra apps y recorta (Admin, confirma)" -ForegroundColor Gray

    Write-Host "`nServicios (simulan; aplican con -Ejecutar)" -ForegroundColor Cyan
    Write-Host "  hiber1        Telemetría" -ForegroundColor Gray
    Write-Host "  hiber2        Auxiliares OEM" -ForegroundColor Gray
    Write-Host "  hiber3        Modo enfoque" -ForegroundColor Gray
    Write-Host "  reversahiber  Restaura (-Fabrica: sesiones antiguas)" -ForegroundColor Gray
    Write-Host "  panestado     Estado actual vs fábrica (solo lectura)" -ForegroundColor Gray

    Write-Host "`nMonitoreo" -ForegroundColor Magenta
    Write-Host "  top           Monitor de recursos" -ForegroundColor Gray
    Write-Host "  focalizar     Apps VIP (no se cierran ni recortan)" -ForegroundColor Gray

    Write-Host "`nLimpieza (simulan; aplican con -Ejecutar)" -ForegroundColor DarkYellow
    Write-Host "  purga         DNS, temporales >1 día, WER, logs Ollama" -ForegroundColor Gray
    Write-Host "  purgap        Kernels Jupyter, runtime, pip, conda" -ForegroundColor Gray

    Write-Host "`nAtajos" -ForegroundColor Green
    Write-Host "  e             Abrir Explorador aquí" -ForegroundColor Gray
    Write-Host "  ex            Salir de la terminal" -ForegroundColor Gray
    Write-Host "  lab           Jupyter Lab con registro de sesión" -ForegroundColor Gray
    Write-Host ""
}

function focalizar {
    while ($true) {
        Clear-Host
        Write-Host "`nAplicaciones protegidas" -ForegroundColor Cyan

        $vips = @($Config.Focalizar.VipProcesses | Where-Object { $_ })
        if ($vips.Count -gt 0) {
            Write-Host "No se cierran en ram1 y ram3, ni se recortan en ram2 y ram3."
            $i = 1
            foreach ($vip in $vips) {
                Write-Host "   [$i] $vip" -ForegroundColor Yellow
                $i++
            }
        }
        else {
            Write-Host "   (Lista vacía)" -ForegroundColor Red
        }

        Write-Host "`nOpciones" -ForegroundColor White
        Write-Host " A - Agregar proceso" -ForegroundColor Green
        Write-Host " R - Remover proceso" -ForegroundColor Red
        Write-Host " X - Volver" -ForegroundColor Gray

        $choice = Read-Host "`nSeleccione una opción"
        switch ($choice.ToUpper()) {
            "A" {
                $newProc = (Read-Host "Nombre del proceso (sin .exe)").Trim() -replace '\.exe$', ''
                if (-not [string]::IsNullOrWhiteSpace($newProc)) {
                    if ($vips -contains $newProc) {
                        Write-Warning "El proceso ya está en la lista."
                    }
                    else {
                        # @() siempre: con un solo elemento PowerShell lo vuelve texto y "+=" concatenaría letras.
                        $Config.Focalizar.VipProcesses = @($vips) + $newProc
                        if (Save-PanopticoConfig) { Write-Host "   Agregado: $newProc" -ForegroundColor Green }
                    }
                }
            }
            "R" {
                $remProc = (Read-Host "Número o nombre del proceso a remover").Trim() -replace '\.exe$', ''
                # El menú numera la lista: acepto también ese número.
                if ($remProc -match '^\d{1,4}$' -and [int]$remProc -ge 1 -and [int]$remProc -le $vips.Count) {
                    $remProc = $vips[[int]$remProc - 1]
                }
                if ($vips -contains $remProc) {
                    $Config.Focalizar.VipProcesses = @($vips | Where-Object { $_ -ne $remProc })
                    if (Save-PanopticoConfig) { Write-Host "   Quitado: $remProc" -ForegroundColor Green }
                }
                else {
                    Write-Warning "Proceso no encontrado en la lista."
                }
            }
            "X" { return }
            default { }
        }
        Start-Sleep -Milliseconds 700
    }
}

# Limpieza

function Get-PanTamanoMB {
    param($Archivos)
    $suma = ($Archivos | Measure-Object -Property Length -Sum).Sum
    if (-not $suma) { return 0 }
    return [math]::Round($suma / 1MB, 1)
}

function Test-PanAntiguo {
    param($Item, [datetime]$Limite)
    # Miro también la creación: un instalador recién extraído conserva fechas de modificación antiguas.
    return ($Item.LastWriteTime -lt $Limite -and $Item.CreationTime -lt $Limite)
}

function Get-PanContenido {
    param([string]$Ruta)
    # Recorro a mano: en PowerShell 5.1, -Recurse entra en los enlaces y saldría de la carpeta temporal.
    foreach ($i in @(Get-ChildItem -LiteralPath $Ruta -Force -ErrorAction SilentlyContinue)) {
        if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        $i
        if ($i.PSIsContainer) { Get-PanContenido $i.FullName }
    }
}

function Remove-PanLista {
    param($Items, [switch]$Recurse)
    # Cuento lo que de verdad se borró, no lo que se intentó.
    $n = 0
    foreach ($i in @($Items)) {
        if (-not $i) { continue }
        try { Remove-Item -LiteralPath $i.FullName -Force -Recurse:$Recurse -ErrorAction Stop; $n++ }
        catch { }
    }
    return $n
}

function purga {
    param(
        [switch]$Ejecutar,
        [ValidateRange(0, 3650)]
        [int]$Dias = 1
    )

    Write-Host "`nPurga del sistema" -ForegroundColor Cyan

    # Solo toco lo que tiene más de $Dias día(s): un instalador en curso (Office, Windows Update)
    # usa %TEMP% y borrarle archivos a mitad lo rompe.
    $limite = (Get-Date).AddDays(-$Dias)

    Write-Host "`n Caché DNS" -ForegroundColor Yellow
    if ($Ejecutar) {
        ipconfig /flushdns > $null 2>&1
        Write-Host "     Vaciada" -ForegroundColor Green
    }
    else {
        Write-Host "     Se vaciaría" -ForegroundColor Cyan
    }

    Write-Host " Temporales con más de $Dias día(s)" -ForegroundColor Yellow
    $rutas = @($env:TEMP)
    if ($env:SystemRoot) { $rutas += (Join-Path $env:SystemRoot 'Temp') }
    foreach ($ruta in $rutas) {
        if (-not $ruta -or -not (Test-Path -LiteralPath $ruta)) { continue }
        $contenido = @(Get-PanContenido $ruta)
        $archivos = @($contenido | Where-Object { -not $_.PSIsContainer -and (Test-PanAntiguo $_ $limite) })
        $mb = Get-PanTamanoMB $archivos

        if (-not $Ejecutar) {
            Write-Host "     $ruta : se borrarían $($archivos.Count) archivos, $mb MB" -ForegroundColor Cyan
            continue
        }

        $borrados = 0; $enUso = 0; $bytes = 0
        foreach ($a in $archivos) {
            try {
                Remove-Item -LiteralPath $a.FullName -Force -ErrorAction Stop
                $borrados++; $bytes += $a.Length
            }
            catch { $enUso++ }
        }
        # Carpetas vacías y antiguas, de la más profunda a la más alta.
        $contenido | Where-Object { $_.PSIsContainer -and (Test-PanAntiguo $_ $limite) } |
        Sort-Object { $_.FullName.Length } -Descending |
        ForEach-Object {
            if (-not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue)) {
                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
            }
        }
        Write-Host "     $ruta : $borrados borrados ($([math]::Round($bytes / 1MB, 1)) MB), $enUso en uso o sin permiso" -ForegroundColor Green
    }

    # Revisar: Ollama en Windows deja sus logs en %LOCALAPPDATA%\Ollama (no en %TEMP%).
    # Conservo app.log, server.log y los 3 rotados más recientes.
    Write-Host " Logs de Ollama" -ForegroundColor Yellow
    $dirOllama = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Ollama' } else { $null }
    if ($dirOllama -and (Test-Path -LiteralPath $dirOllama)) {
        $viejos = @(Get-ChildItem -LiteralPath $dirOllama -Filter '*.log' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notin @('app.log', 'server.log') } |
            Sort-Object LastWriteTime -Descending |
            Select-Object -Skip 3)
        if ($viejos.Count -eq 0) {
            Write-Host "     - Nada que rotar" -ForegroundColor DarkGray
        }
        elseif ($Ejecutar) {
            Write-Host "     Borrados: $(Remove-PanLista $viejos) de $($viejos.Count) logs antiguos" -ForegroundColor Green
        }
        else {
            Write-Host "     Se borrarían: $($viejos.Count) logs antiguos ($(Get-PanTamanoMB $viejos) MB)" -ForegroundColor Cyan
        }
    }
    else {
        Write-Host "     - Carpeta no encontrada" -ForegroundColor DarkGray
    }

    Write-Host " Reportes archivados de Windows (WER)" -ForegroundColor Yellow
    $werPath = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportArchive' } else { $null }
    if ($werPath -and (Test-Path -LiteralPath $werPath)) {
        $items = @(Get-ChildItem -LiteralPath $werPath -Force -ErrorAction SilentlyContinue)
        if ($Ejecutar) {
            Write-Host "     Borrados: $(Remove-PanLista $items -Recurse) de $($items.Count) reportes" -ForegroundColor Green
        }
        else {
            Write-Host "     Se borrarían: $($items.Count) reportes" -ForegroundColor Cyan
        }
    }
    else {
        Write-Host "     - Sin reportes" -ForegroundColor DarkGray
    }

    if ($Ejecutar) { Write-Host "`nPurga terminada" -ForegroundColor Cyan }
    else { Write-PanAvisoSimulacion 'purga' }
}

function purgap {
    param([switch]$Ejecutar)

    Write-Host "`nPurga del entorno de trabajo" -ForegroundColor Cyan

    Write-Host "`n Kernels Jupyter" -ForegroundColor Yellow
    $kernels = @(Get-CimInstance Win32_Process -Filter "Name='python.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like "*ipykernel*" })
    if ($kernels.Count -eq 0) {
        Write-Host "     - Sin kernels activos" -ForegroundColor DarkGray
    }
    elseif ($Ejecutar) {
        $cerrados = 0
        foreach ($k in $kernels) {
            try { Stop-Process -Id $k.ProcessId -Force -ErrorAction Stop; $cerrados++ }
            catch { }
        }
        Write-Host "     $cerrados de $($kernels.Count) kernels cerrados" -ForegroundColor Green
    }
    else {
        Write-Host "     Se cerrarían $($kernels.Count) kernels (se pierden sus variables en memoria)" -ForegroundColor Cyan
    }

    Write-Host " Jupyter runtime (>24 h)" -ForegroundColor Yellow
    $jPath = if ($env:APPDATA) { Join-Path $env:APPDATA 'jupyter\runtime' } else { $null }
    if ($jPath -and (Test-Path -LiteralPath $jPath)) {
        $garbage = @(Get-ChildItem -LiteralPath $jPath -Filter *.json -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt (Get-Date).AddHours(-24) })
        if ($garbage.Count -eq 0) {
            Write-Host "     - Nada antiguo" -ForegroundColor DarkGray
        }
        elseif ($Ejecutar) {
            Write-Host "     Borrados: $(Remove-PanLista $garbage) de $($garbage.Count) archivos" -ForegroundColor Green
        }
        else {
            Write-Host "     Se borrarían: $($garbage.Count) archivos" -ForegroundColor Cyan
        }
    }
    else {
        Write-Host "     - Carpeta no encontrada" -ForegroundColor DarkGray
    }

    # python -m pip: uso el pip del Python activo y no un pip.exe suelto de otro entorno.
    Write-Host " Caché pip" -ForegroundColor Yellow
    if (Get-Command python -ErrorAction SilentlyContinue) {
        if ($Ejecutar) {
            & python -m pip cache purge 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) { Write-Host "     Purgada" -ForegroundColor Green }
            else { Write-Host "     x pip devolvió código $LASTEXITCODE" -ForegroundColor Red }
        }
        else {
            $dir = & python -m pip cache dir 2>$null
            Write-Host "     Se purgaría: $dir" -ForegroundColor Cyan
        }
    }
    else {
        Write-Host "     - python no está en PATH" -ForegroundColor DarkGray
    }

    # conda en un Job: el Job es otro proceso sin el hook de conda, así que le paso la ruta al .exe.
    Write-Host " Conda clean" -ForegroundColor Yellow
    $condaExe = Resolve-PanopticoRuta $Config.Paths.CondaHookApp (Join-Path $HOME 'anaconda3\Scripts\conda.exe')
    if (Test-Path -LiteralPath $condaExe) {
        if ($Ejecutar) {
            $job = Start-Job -ScriptBlock { param($exe) & $exe clean --index-cache --tarballs -y } -ArgumentList $condaExe
            Write-Host "     Job $($job.Id) iniciado. Resultado: Receive-Job -Id $($job.Id) -Wait" -ForegroundColor Green
        }
        else {
            Write-Host "     Se ejecutaría: conda clean --index-cache --tarballs -y" -ForegroundColor Cyan
        }
    }
    else {
        Write-Host "     - conda.exe no encontrado en $condaExe" -ForegroundColor DarkGray
    }

    if ($Ejecutar) { Write-Host "`nPurga terminada" -ForegroundColor Cyan }
    else { Write-PanAvisoSimulacion 'purgap' }
}

# Jupyter y atajos

function lab {
    if (-not (Get-Command jupyter -ErrorAction SilentlyContinue)) {
        Write-Host "`nJupyter Lab no está instalado o no está en PATH." -ForegroundColor Yellow
        Write-Host "Instalar con: " -NoNewline -ForegroundColor Gray
        Write-Host "conda install -c conda-forge jupyterlab" -ForegroundColor Cyan
        return
    }

    $logPath = Join-Path $HOME 'Documents\.session_logs.txt'
    $startTime = Get-Date

    Write-Host "`nJupyter Lab" -ForegroundColor Cyan

    Add-Content -Path $logPath -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm')] Jupyter Lab - Inicio" -Encoding UTF8

    try {
        & jupyter lab
    }
    catch {
        Write-Host "Error al iniciar Jupyter Lab: $_" -ForegroundColor Red
        return
    }

    $duration = (Get-Date) - $startTime
    $hours = [math]::Floor($duration.TotalHours)
    $minutes = $duration.Minutes
    Add-Content -Path $logPath -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm')] Jupyter Lab - Fin (Duración: ${hours}h ${minutes}m)" -Encoding UTF8
    Write-Host "`nSesión registrada en: $logPath" -ForegroundColor Green
}

function e { explorer . }
function ex { exit }

Write-Host "`nPanóptico $($global:PanopticoEnv.Version). Comandos: pan" -ForegroundColor Green
if ($global:PanopticoEnv.IsAdmin) { Write-Host "Consola de administrador" -ForegroundColor Red }
