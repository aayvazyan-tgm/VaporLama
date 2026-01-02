param (
    [string]$Command,
    [string]$Argument
)

$BaseDir = $PSScriptRoot
$DataRel = Join-Path $BaseDir "data"
$OllamaRel = Join-Path $DataRel "ollama"
$TemplateRel = Join-Path $DataRel "openwebui"
$SessionsRel = Join-Path $BaseDir "sessions"

# Ensure directories exist
New-Item -ItemType Directory -Force -Path $OllamaRel | Out-Null
New-Item -ItemType Directory -Force -Path $TemplateRel | Out-Null
New-Item -ItemType Directory -Force -Path $SessionsRel | Out-Null

function Show-Help {
    Write-Host "Usage: .\manager.ps1 [command]"
    Write-Host ""
    Write-Host "Commands:"
    Write-Host "  template       Start the persistent template instance (Port 3000)"
    Write-Host "  usage [port]   Start an ephemeral clone (Default Port: random)"
    Write-Host "  pull [model]   Pull a model into the template instance"
    Write-Host "  check-gpu      Verify GPU access inside the template"
    Write-Host "  help           Show this help message"
}

function Start-Template {
    Write-Host "Starting TEMPLATE instance..."
    Write-Host "Models: $OllamaRel"
    Write-Host "Data:   $TemplateRel"
    
    $env:CONTAINER_PREFIX = "template"
    $env:OLLAMA_VOLUME = $OllamaRel
    $env:OPENWEBUI_VOLUME = $TemplateRel
    $env:WEB_PORT = "3000"
    $env:OLLAMA_PORT = "11434"

    docker compose -p ai-template up -d
    Write-Host "Template running at http://localhost:3000"
}

function Start-Usage {
    param ([string]$PortArg)

    $SessionId = "session-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    
    if ([string]::IsNullOrEmpty($PortArg)) {
        $Port = Get-Random -Minimum 8000 -Maximum 9000
    } else {
        $Port = $PortArg
    }

    $SessionDir = Join-Path $SessionsRel $SessionId
    New-Item -ItemType Directory -Force -Path $SessionDir | Out-Null

    Write-Host "Starting USAGE instance ($SessionId)..."
    Write-Host "Models: $OllamaRel (Shared)"
    Write-Host "Data:   $SessionDir (Ephemeral)"
    Write-Host "Port:   $Port"

    # Clone template config if it exists
    if ((Test-Path $TemplateRel) -and (Get-ChildItem $TemplateRel)) {
        Write-Host "Cloning template configuration..."
        Copy-Item -Path "$TemplateRel\*" -Destination $SessionDir -Recurse -Force
    }

    $env:CONTAINER_PREFIX = $SessionId
    $env:OLLAMA_VOLUME = $OllamaRel
    $env:OPENWEBUI_VOLUME = $SessionDir
    $env:WEB_PORT = $Port
    $env:OLLAMA_PORT = (Get-Random -Minimum 11435 -Maximum 12435).ToString()

    try {
        # Run attached so we can catch exit
        docker compose -p $SessionId up
    }
    finally {
        Write-Host "`nStopping session $SessionId..."
        # Ensure containers are removed
        docker compose -p $SessionId down
        
        Write-Host "Cleaning up data..."
        # Safety check to ensure we are only deleting inside sessions dir
        if ($SessionDir -match "sessions") {
            Remove-Item -Path $SessionDir -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host "Session data deleted."
        }
    }
}

function Pull-Model {
    param ([string]$ModelName)
    if ([string]::IsNullOrEmpty($ModelName)) {
        Write-Error "Error: No model name provided."
        Write-Host "Usage: .\manager.ps1 pull <model-name>"
        exit 1
    }
    Write-Host "Pulling model: $ModelName..."
    # 'winpty' is sometimes needed for interactive mode in Git Bash, but strictly PowerShell usually handles 'docker exec -it' fine.
    docker exec -it template-ollama ollama pull $ModelName
}

function Check-Gpu {
    Write-Host "Checking GPU status in template-ollama..."
    docker exec -it template-ollama nvidia-smi
    if ($LASTEXITCODE -eq 0) {
        Write-Host "SUCCESS: NVIDIA GPU is accessible." -ForegroundColor Green
    } else {
        Write-Host "ERROR: nvidia-smi failed. Check your host drivers and Docker runtime." -ForegroundColor Red
    }
}

# Main Switch
switch ($Command) {
    "template" { Start-Template }
    "usage" { Start-Usage -PortArg $Argument }
    "pull" { Pull-Model -ModelName $Argument }
    "check-gpu" { Check-Gpu }
    Default { Show-Help }
}
