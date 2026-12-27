# Copia Panóptico desde la carpeta de trabajo a la de uso.
# Guardar como deploy.ps1 y ajustar las rutas.

$Source = "$env:USERPROFILE\Dev\PowerShell"
$Target = "$env:USERPROFILE\Documents\PowerShell"

Write-Host "Copiando a $Target"

if (-not (Test-Path $Source)) {
    Write-Host "No existe la carpeta: $Source" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path $Target)) {
    New-Item -ItemType Directory -Path $Target -Force | Out-Null
}

$Exclude = @('.git', '.gitignore', 'deploy.ps1', 'README.md', '*.log')
Get-ChildItem $Source -Exclude $Exclude | Copy-Item -Destination $Target -Recurse -Force

Write-Host "Copia terminada"
