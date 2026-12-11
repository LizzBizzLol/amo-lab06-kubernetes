param(
    [ValidatePattern('^[0-9]{2,3}$')][string]$Student = '01',
    [ValidateSet('docker-desktop','minikube')][string]$Context = 'docker-desktop',
    [ValidateRange(1024,65535)][int]$LocalPort = 18086,
    [ValidatePattern('^k8s-[0-9]{8}-[0-9]{6}-[0-9]{3}$')][string]$ResumeEvidence
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
Set-Location -LiteralPath $PSScriptRoot
$ns = "ml-inference-student$Student"
$number = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
if ($ResumeEvidence) {
    $dir = (Resolve-Path -LiteralPath "evidence/$ResumeEvidence").Path
    if (-not (Test-Path -LiteralPath (Join-Path $dir '03-self-healing.log'))) {
        throw 'Resume requires the recorded first three experiments.'
    }
} else {
    $dir = (New-Item -ItemType Directory -Path "evidence/k8s-$number").FullName
}
$name = 'inference-api'
$label = 'app=inference-api'
$kube = (Get-Command kubectl -ErrorAction Stop).Source
$baseUrl = "http://127.0.0.1:$LocalPort"

function Invoke-Logged([string]$Exe, [string[]]$Arguments) {
    ('> ' + $Exe + ' ' + ($Arguments -join ' ')) | Tee-Object -FilePath $script:log -Append
    & $Exe @Arguments 2>&1 | Tee-Object -FilePath $script:log -Append
    if ($LASTEXITCODE) { throw "$Exe exited with code $LASTEXITCODE" }
}

function K { Invoke-Logged $kube (@('--context', $Context) + $args) }
function InLab { K -n $ns @args }
function Begin-Step([string]$Step) { $script:log = Join-Path $dir "$Step.log" }

function Publish-Image([string]$Version, [string]$BuildDirectory, [string]$Fault = 'none') {
    $tag = "${name}:$Version"
    $build = @('--context','desktop-linux','build','-t',$tag)
    if ($BuildDirectory -eq 'app') { $build += @('--build-arg',"MODEL_VERSION=$Version",'--build-arg',"FAULT_MODE=$Fault") }
    Invoke-Logged docker ($build + $BuildDirectory)
    if ($Context -eq 'minikube') {
        # Pass an archive from the explicit Docker context to minikube.
        $tar = Join-Path $dir "image-$Version-$Fault.tar"
        Invoke-Logged docker @('--context','desktop-linux','image','save','--platform=linux/amd64','--output',$tar,$tag)
        Invoke-Logged minikube @('image','load','--overwrite=true',$tar)
    }
}

function Apply-Phase([string]$Overlay) {
    if ($Student -eq '01') { K apply -k $Overlay; return }
    $yaml = & $kube kustomize $Overlay
    if ($LASTEXITCODE) { throw 'Cannot render manifests' }
    $yaml = $yaml -replace 'ml-inference-student01', $ns
    "> kubectl kustomize $Overlay (namespace $ns) | kubectl apply -f -" | Tee-Object -FilePath $script:log -Append
    $yaml | & $kube --context $Context apply -f - 2>&1 | Tee-Object -FilePath $script:log -Append
    if ($LASTEXITCODE) { throw 'Cannot apply manifests' }
}

function Wait-Rollout { InLab rollout status "deployment/$name" --timeout=180s }

function Request([string]$Path, [int]$Expected = 200, [string]$Body = '') {
    $tmp = Join-Path $dir '.response.tmp'
    $curl = @('--silent','--show-error','--max-time','8','--output',$tmp,'--write-out','%{http_code}')
    if ($Body) { $curl += @('-X','POST','-H','Content-Type: application/json','--data-binary',"@$Body") }
    "> curl.exe $($curl -join ' ') $baseUrl$Path" | Tee-Object -FilePath $script:log -Append
    $status = & curl.exe @curl "$baseUrl$Path"
    if ($LASTEXITCODE) { throw 'curl connection failed' }
    "HTTP $status" | Tee-Object -FilePath $script:log -Append
    Get-Content -Raw -Encoding UTF8 -LiteralPath $tmp | Tee-Object -FilePath $script:log -Append
    if ([int]$status -ne $Expected) { throw "Expected HTTP $Expected, got $status" }
}

function Via-Forward([string]$Resource, [int]$RemotePort, [scriptblock]$Action) {
    $stdout = Join-Path $dir '.forward.out'
    $stderr = Join-Path $dir '.forward.err'
    $proc = Start-Process -FilePath $kube -ArgumentList @('--context',$Context,'-n',$ns,'port-forward','--address','127.0.0.1',$Resource,"${LocalPort}:$RemotePort") -RedirectStandardOutput $stdout -RedirectStandardError $stderr -WindowStyle Hidden -PassThru
    try {
        for ($attempt = 0; $attempt -lt 35; $attempt++) {
            if ($proc.HasExited) { throw (Get-Content -Raw -LiteralPath $stderr) }
            if (Select-String -LiteralPath $stdout -Pattern 'Forwarding from 127.0.0.1' -Quiet -ErrorAction SilentlyContinue) {
                & $Action
                return
            }
            Start-Sleep -Milliseconds 400
        }
        throw 'Timed out opening a localhost port-forward'
    } finally {
        if (-not $proc.HasExited) { Stop-Process -Id $proc.Id }
    }
}

function Snapshot-Ready([int]$Count) {
    $until = (Get-Date).AddMinutes(2)
    do {
        $summary = & $kube --context $Context -n $ns get pods -l $label -o json | ConvertFrom-Json
        if ($LASTEXITCODE) { throw 'Cannot list pods' }
        $all = @($summary.items | Where-Object { $_ })
        $ready = @($all | Where-Object { -not $_.metadata.deletionTimestamp -and ($_.status.conditions | Where-Object { $_.type -eq 'Ready' -and $_.status -eq 'True' }) })
        if ($all.Count -eq $Count -and $ready.Count -eq $Count) {
            InLab get pods -l $label -o wide
            return
        }
        Start-Sleep -Seconds 1
    } while ((Get-Date) -lt $until)
    InLab get pods -l $label -o wide
    throw "Expected $Count ready pods"
}

if (-not $ResumeEvidence) {
Begin-Step '00-cluster'
K get nodes -o wide
$exists = & $kube --context $Context get namespace $ns --ignore-not-found -o name
if ($LASTEXITCODE -or $exists) { throw "Use a fresh namespace: $ns is not available." }
if (-not (Test-Path -LiteralPath 'model/model.pkl')) { throw 'Run model/train.py first.' }

Begin-Step '01-deploy-v1'
Publish-Image 'v1.0' app
Apply-Phase k8s
Wait-Rollout
InLab get all
Via-Forward "svc/$name" 80 { Request /health; Request /infer }

foreach ($count in @(2,4,1)) {
    Begin-Step "02-scale-$count"
    InLab scale "deployment/$name" "--replicas=$count"
    Snapshot-Ready $count
}

Begin-Step '03-self-healing'
$old = & $kube --context $Context -n $ns get pods -l $label -o 'jsonpath={.items[0].metadata.name}'
if ($LASTEXITCODE -or -not $old) { throw 'Missing lab pod' }
InLab get pod $old
InLab delete pod $old --wait=true --timeout=90s
Snapshot-Ready 1
$replacement = & $kube --context $Context -n $ns get pods -l $label -o 'jsonpath={.items[0].metadata.name}'
if ($LASTEXITCODE -or -not $replacement -or $replacement -eq $old) { throw 'No replacement pod observed' }
}

Begin-Step '04-infer-failure-no-probe'
Publish-Image 'v1.0' app infer
InLab rollout restart "deployment/$name"
Wait-Rollout
Snapshot-Ready 1
Via-Forward "svc/$name" 80 { Request /health; Request /infer 500 }

Begin-Step '05-readiness'
Apply-Phase k8s-ready
InLab get pods -l $label
Wait-Rollout
Snapshot-Ready 1
Via-Forward "svc/$name" 80 { Request /health; Request /infer 500 }

Begin-Step '06-health-and-infer-failure'
Publish-Image 'v1.0' app both
$old = & $kube --context $Context -n $ns get pods -l $label -o 'jsonpath={.items[0].metadata.name}'
if ($LASTEXITCODE -or -not $old) { throw 'Missing ready lab pod' }
InLab rollout restart "deployment/$name"
$badPod = $null
for ($attempt = 0; $attempt -lt 35; $attempt++) {
    $all = & $kube --context $Context -n $ns get pods -l $label -o json | ConvertFrom-Json
    if ($LASTEXITCODE) { throw 'Cannot list pods' }
    $badPod = $all.items | Where-Object { $_.metadata.name -ne $old -and $_.status.phase -eq 'Running' } | Select-Object -First 1
    if ($badPod) { break }
    Start-Sleep -Seconds 1
}
if (-not $badPod) { throw 'New pod never reached Running' }
$badName = $badPod.metadata.name
Via-Forward "pod/$badName" 8000 { Request /health 500; Request /infer 500 }
InLab get pods -l $label -o wide
InLab get endpointslice -l "kubernetes.io/service-name=$name" -o 'custom-columns=PODS:.endpoints[*].targetRef.name,READY:.endpoints[*].conditions.ready'
InLab describe pod $badName

Begin-Step '07-rollout-v2'
Publish-Image 'v2.0' app
Apply-Phase k8s-v2
InLab get pods -l $label
Wait-Rollout
Snapshot-Ready 1
InLab get rs -l $label
InLab rollout history "deployment/$name"
foreach ($size in @('sentence','paragraph','text')) {
    Begin-Step "08-api-v2-$size"
    Via-Forward "svc/$name" 80 { Request "/infer?size=$size" }
}

Begin-Step '09-model-v3'
Publish-Image 'v3.0' model
Apply-Phase k8s-final
Wait-Rollout
Snapshot-Ready 1
InLab get all
Via-Forward "svc/$name" 80 {
    Request /health
    Request /predict 200 'model/sample.json'
}
Write-Host "Evidence: $dir"
