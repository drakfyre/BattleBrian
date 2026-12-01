<#
  BattleBrian scan pipeline for Windows: photos of a person -> textured 3D model (OBJ).
  Same steps as tools/recon.sh on Fathom, using the official Windows builds of
  COLMAP 4.2.1 and OpenMVS 2.4.0. Uses the NVIDIA GPU when there is one.

  Folder layout (see the checklist page):
    BattleBrian\
      recon.ps1
      tools\colmap\    <- unzip colmap-x64-windows-cuda.zip (or -nocuda) here
      tools\openmvs\   <- unzip OpenMVS_Windows_x64_CUDA.7z (or OpenMVS_Windows_x64.zip) here
      scans\Brian\photos\   <- the photos

  Run (from that folder, in PowerShell):
    powershell -ExecutionPolicy Bypass -File .\recon.ps1 -Photos scans\Brian\photos -Out scans\Brian\out

  Options:
    -Quality fast|normal|high   fast = quick preview, high = full-size images (slow, lots of VRAM)
    -SafeTexture                re-texture with seam leveling off (use if the texture has black/neon blobs)
    -Cpu                        don't use the GPU even if one is found
  A run that stops can be started again with the same command: finished steps are skipped.
#>
param(
  [Parameter(Mandatory = $true)][string]$Photos,
  [Parameter(Mandatory = $true)][string]$Out,
  [ValidateSet('fast', 'normal', 'high')][string]$Quality = 'normal',
  [switch]$SafeTexture,
  [switch]$Cpu,
  [string]$Tools = (Join-Path $PSScriptRoot 'tools')
)

$ErrorActionPreference = 'Stop'
$started = Get-Date

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$log = Join-Path $Out 'recon.log'

function Step([string]$msg) {
  $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $msg
  Write-Host ''
  Write-Host $line -ForegroundColor Cyan
  Add-Content -Path $log -Value $line
}

function Fail([string]$msg) {
  Write-Host ''
  Write-Host "FAILED: $msg" -ForegroundColor Red
  Write-Host "Details are in $log"
  Add-Content -Path $log -Value "FAILED: $msg"
  exit 1
}

# Quote one argument for a Windows command line (Start-Process doesn't do it for us).
function Q([string]$a) {
  if ($a -match '[\s"]') { return '"' + ($a -replace '"', '\"') + '"' }
  return $a
}

# Run a tool, wait, append its output to the log, fail on a non-zero exit code.
function Run([string]$exe, [string[]]$argv) {
  $o = Join-Path $Out '_stdout.txt'
  $e = Join-Path $Out '_stderr.txt'
  $argLine = ($argv | ForEach-Object { Q $_ }) -join ' '
  Add-Content -Path $log -Value "> $exe $argLine"
  $p = Start-Process -FilePath $exe -ArgumentList $argLine -NoNewWindow -Wait -PassThru `
         -RedirectStandardOutput $o -RedirectStandardError $e
  Get-Content $o, $e -ErrorAction SilentlyContinue | Add-Content -Path $log
  $code = $p.ExitCode
  if ($code -eq -1073741515) {
    Fail ("{0} couldn't start: a DLL is missing. Install the Microsoft Visual C++ Redistributable (x64): https://aka.ms/vs/17/release/vc_redist.x64.exe" -f (Split-Path $exe -Leaf))
  }
  if ($null -ne $code -and $code -ne 0) { Fail ("{0} exited with code {1}" -f (Split-Path $exe -Leaf), $code) }
}

function Find-Exe([string]$name) {
  $hit = Get-ChildItem -Path $Tools -Recurse -Filter $name -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $hit) { Fail "Couldn't find $name under $Tools. Unzip COLMAP into tools\colmap and OpenMVS into tools\openmvs." }
  return $hit.FullName
}

# ---- tools ------------------------------------------------------------------
$colmap = Find-Exe 'colmap.exe'
$colmapRoot = Split-Path (Split-Path $colmap -Parent) -Parent
# What the release's COLMAP.bat does: put its lib folder on PATH.
$env:PATH = (Join-Path $colmapRoot 'lib') + ';' + (Split-Path $colmap -Parent) + ';' + $env:PATH
$env:QT_PLUGIN_PATH = (Join-Path $colmapRoot 'lib') + ';' + $env:QT_PLUGIN_PATH
$mvsDir = Split-Path (Find-Exe 'DensifyPointCloud.exe') -Parent
$env:PATH = $mvsDir + ';' + $env:PATH
function MVS([string]$name) { return (Join-Path $mvsDir "$name.exe") }

$gpu = 0
if (-not $Cpu) {
  $cards = (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) -join ', '
  if ($cards -match 'NVIDIA') { $gpu = 1 }
  Step "Graphics: $cards"
}
if ($gpu -eq 1) { Step 'Using the NVIDIA GPU' } else { Step 'Using the CPU only (this will be much slower)' }

switch ($Quality) {
  'fast'   { $res = 2; $maxSize = 2000 }
  'normal' { $res = 1; $maxSize = 3200 }
  'high'   { $res = 0; $maxSize = 4000 }
}

# ---- 0. images --------------------------------------------------------------
if (Test-Path $Photos -PathType Container) {
  $imgs = (Resolve-Path $Photos).Path
} else {
  $imgs = Join-Path $Out 'images'
  if (-not (Test-Path $imgs)) {
    if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
      Fail 'Video input needs ffmpeg on PATH (winget install ffmpeg). Or pass a folder of photos instead.'
    }
    Step 'Pulling frames out of the video'
    New-Item -ItemType Directory -Force -Path $imgs | Out-Null
    $ffmpeg = (Get-Command ffmpeg).Source
    Run $ffmpeg @('-loglevel', 'error', '-i', $Photos, '-vf', 'fps=2,mpdecimate', '-q:v', '2', (Join-Path $imgs 'frame_%04d.jpg'))
  }
}
$n = @(Get-ChildItem -Path $imgs -File | Where-Object { $_.Extension -match '^\.(jpe?g|png)$' }).Count
Step "Using $n images from $imgs"
if ($n -lt 20) { Fail "Only $n images. Aim for 100-150 (see the capture guide)." }

# ---- 1. camera positions (COLMAP) ---------------------------------------------
$db = Join-Path $Out 'colmap.db'
$sparse = Join-Path $Out 'sparse'
if (-not (Test-Path (Join-Path $sparse '0\cameras.bin'))) {
  Step 'COLMAP: finding features'
  Run $colmap @('feature_extractor', '--database_path', $db, '--image_path', $imgs,
    '--ImageReader.single_camera', '1', '--ImageReader.camera_model', 'OPENCV',
    '--FeatureExtraction.use_gpu', "$gpu", '--FeatureExtraction.max_image_size', "$maxSize")
  Step 'COLMAP: matching photos'
  Run $colmap @('exhaustive_matcher', '--database_path', $db, '--FeatureMatching.use_gpu', "$gpu")
  Step 'COLMAP: placing cameras'
  New-Item -ItemType Directory -Force -Path $sparse | Out-Null
  Run $colmap @('mapper', '--database_path', $db, '--image_path', $imgs, '--output_path', $sparse)
  if (-not (Test-Path (Join-Path $sparse '0\cameras.bin'))) { Fail "COLMAP couldn't place the cameras. Usually: too few photos, blur, or plain surfaces." }
}
$extra = @(Get-ChildItem -Path $sparse -Directory).Count
if ($extra -gt 1) { Step "Note: COLMAP split the photos into $extra groups; using group 0. If the model is missing parts, the photos didn't overlap enough." }

$up = Join-Path $Out 'sparse_up'
if (-not (Test-Path (Join-Path $up 'cameras.bin'))) {
  Step 'COLMAP: standing the model upright'
  New-Item -ItemType Directory -Force -Path $up | Out-Null
  Run $colmap @('model_orientation_aligner', '--image_path', $imgs, '--input_path', (Join-Path $sparse '0'), '--output_path', $up)
}

$dense = Join-Path $Out 'dense'
if (-not (Test-Path (Join-Path $dense 'sparse'))) {
  Step 'COLMAP: undistorting photos'
  Run $colmap @('image_undistorter', '--image_path', $imgs, '--input_path', $up,
    '--output_path', $dense, '--output_type', 'COLMAP', '--max_image_size', "$maxSize")
}

# ---- 2. dense model, mesh, texture (OpenMVS) ----------------------------------
$mvs = Join-Path $Out 'mvs'
New-Item -ItemType Directory -Force -Path $mvs | Out-Null
$w = @('-w', $mvs)

if (-not (Test-Path (Join-Path $mvs 'scene.mvs'))) {
  Step 'OpenMVS: importing'
  Run (MVS 'InterfaceCOLMAP') (@('-i', $dense, '-o', (Join-Path $mvs 'scene.mvs'), '--image-folder', (Join-Path $dense 'images')) + $w)
}
if (-not (Test-Path (Join-Path $mvs 'scene_dense.mvs'))) {
  Step 'OpenMVS: dense point cloud (the slow part)'
  Run (MVS 'DensifyPointCloud') (@((Join-Path $mvs 'scene.mvs'), '--resolution-level', "$res") + $w)
}
if (-not (Test-Path (Join-Path $mvs 'scene_dense_mesh.ply'))) {
  Step 'OpenMVS: building the mesh'
  Run (MVS 'ReconstructMesh') (@((Join-Path $mvs 'scene_dense.mvs'), '-p', (Join-Path $mvs 'scene_dense.ply')) + $w)
}
if (-not (Test-Path (Join-Path $mvs 'scene_dense_mesh_refine.ply'))) {
  Step 'OpenMVS: refining the mesh'
  Run (MVS 'RefineMesh') (@((Join-Path $mvs 'scene_dense.mvs'), '-m', (Join-Path $mvs 'scene_dense_mesh.ply'),
    '-o', (Join-Path $mvs 'scene_dense_mesh_refine.mvs'), '--resolution-level', "$($res + 1)") + $w)
}

if ($SafeTexture) { $name = 'model_safe'; $level = '0' } else { $name = 'model'; $level = '1' }
if (-not (Test-Path (Join-Path $Out "$name.obj"))) {
  Step 'OpenMVS: texturing'
  Run (MVS 'TextureMesh') (@((Join-Path $mvs 'scene_dense.mvs'), '-m', (Join-Path $mvs 'scene_dense_mesh_refine.ply'),
    '-o', (Join-Path $Out "$name.mvs"), '--export-type', 'obj', '--resolution-level', "$res",
    '--global-seam-leveling', $level, '--local-seam-leveling', $level) + $w)
}

Remove-Item (Join-Path $Out '_stdout.txt'), (Join-Path $Out '_stderr.txt') -ErrorAction SilentlyContinue
$mins = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)
Step "DONE in $mins min -> $(Join-Path $Out "$name.obj")"
Write-Host 'Open it in Blender (File > Import > Wavefront OBJ) or drag it into https://3dviewer.net'
Write-Host 'Bring the whole out folder home (the .obj, .mtl and the texture image go together).'
