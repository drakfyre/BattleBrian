#!/data/data/com.termux/files/usr/bin/bash
# recon.sh — photos (or a video) of a person → textured mesh, CPU only.
#
#   tools/recon.sh <images-dir | video-file> <out-dir> [--fast]
#
# Stages (each is skipped if its output already exists, so a killed run resumes):
#   0. video → sharp frames (ffmpeg, ~2 fps)          → out/images
#   1. COLMAP features + exhaustive matching + mapper  → out/sparse/0
#   2. COLMAP undistort                                → out/dense
#   3. OpenMVS: InterfaceCOLMAP → DensifyPointCloud → ReconstructMesh → RefineMesh → TextureMesh
#      → out/mvs/scene_dense_mesh_refine_texture.{ply,png}  (+ .glb copy via trimesh)
#
# --fast: lower resolution dense step (quick preview; use for tests).
# Threads default to 3 (Fathom has ~7 GB RAM shared with the desktop). Override: THREADS=n.
set -euo pipefail
export PATH="$PREFIX/bin/OpenMVS:$PATH"   # OpenMVS installs its tools here

src=${1:?usage: recon.sh <images-dir|video> <out-dir> [--fast]}
out=${2:?usage: recon.sh <images-dir|video> <out-dir> [--fast]}
fast=${3:-}
THREADS=${THREADS:-3}
MAXSIZE=${MAXSIZE:-2000}     # longest image side used for features/dense

mkdir -p "$out"
out=$(cd "$out" && pwd)
log="$out/recon.log"
step() { printf '\n[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$log"; }

# ---- 0. images ---------------------------------------------------------------
if [ -d "$src" ]; then
  imgs=$(cd "$src" && pwd)
else
  imgs="$out/images"
  if [ ! -d "$imgs" ]; then
    step "Extracting frames from video"
    mkdir -p "$imgs"
    # 2 fps, keep the sharpest-looking frames by letting ffmpeg drop near-duplicates
    ffmpeg -loglevel error -i "$src" -vf "fps=2,mpdecimate,scale='if(gt(iw,ih),$MAXSIZE,-2)':'if(gt(iw,ih),-2,$MAXSIZE)'" \
      -q:v 2 "$imgs/frame_%04d.jpg"
  fi
fi
n=$(find "$imgs" -maxdepth 1 -iregex '.*\.\(jpe?g\|png\)' | wc -l)
step "Using $n images from $imgs"

# ---- 1. sparse (COLMAP) ------------------------------------------------------
db="$out/colmap.db"
if [ ! -f "$out/sparse/0/cameras.bin" ]; then
  step "COLMAP: feature extraction"
  colmap feature_extractor --database_path "$db" --image_path "$imgs" \
    --ImageReader.single_camera 1 --ImageReader.camera_model OPENCV \
    --FeatureExtraction.use_gpu 0 --FeatureExtraction.num_threads "$THREADS" \
    --FeatureExtraction.max_image_size "$MAXSIZE" >>"$log" 2>&1
  step "COLMAP: matching"
  colmap exhaustive_matcher --database_path "$db" \
    --FeatureMatching.use_gpu 0 --FeatureMatching.num_threads "$THREADS" >>"$log" 2>&1
  step "COLMAP: mapping (camera poses)"
  mkdir -p "$out/sparse"
  colmap mapper --database_path "$db" --image_path "$imgs" --output_path "$out/sparse" >>"$log" 2>&1
  [ -f "$out/sparse/0/cameras.bin" ] || { step "FAILED: COLMAP couldn't place the cameras (see $log)."; exit 1; }
fi
reg=$(colmap model_analyzer --path "$out/sparse/0" 2>&1 | sed -n 's/.*Registered images: *//p' | head -1)
step "COLMAP placed ${reg:-?} of $n images"

# Stand the model upright (COLMAP's frame is arbitrary). Uses the fact that photos
# are taken with the camera roughly level; result has gravity along +Y (Y down).
if [ ! -f "$out/sparse_up/cameras.bin" ]; then
  step "COLMAP: aligning upright"
  mkdir -p "$out/sparse_up"
  colmap model_orientation_aligner --image_path "$imgs" --input_path "$out/sparse/0" \
    --output_path "$out/sparse_up" >>"$log" 2>&1
fi

# ---- 2. undistort ------------------------------------------------------------
if [ ! -d "$out/dense/sparse" ]; then
  step "COLMAP: undistorting"
  colmap image_undistorter --image_path "$imgs" --input_path "$out/sparse_up" \
    --output_path "$out/dense" --output_type COLMAP --max_image_size "$MAXSIZE" >>"$log" 2>&1
fi

# ---- 3. OpenMVS --------------------------------------------------------------
mvs="$out/mvs"; mkdir -p "$mvs"; cd "$mvs"
if [ "$fast" = "--fast" ]; then RES=2; else RES=1; fi
common=(--max-threads "$THREADS" -w "$mvs")

[ -f scene.mvs ] || { step "OpenMVS: import"; InterfaceCOLMAP -i "$out/dense" -o scene.mvs --image-folder "$out/dense/images" "${common[@]}" >>"$log" 2>&1; }
[ -f scene_dense.mvs ] || { step "OpenMVS: dense point cloud (slow)"; DensifyPointCloud scene.mvs --resolution-level "$RES" "${common[@]}" >>"$log" 2>&1; }
[ -f scene_dense_mesh.ply ] || { step "OpenMVS: mesh"; ReconstructMesh scene_dense.mvs -p scene_dense.ply "${common[@]}" >>"$log" 2>&1; }
[ -f scene_dense_mesh_refine.ply ] || { step "OpenMVS: refine mesh (slow)"; RefineMesh scene_dense.mvs -m scene_dense_mesh.ply -o scene_dense_mesh_refine.mvs --resolution-level "$((RES+1))" "${common[@]}" >>"$log" 2>&1; }
[ -f scene_dense_mesh_refine_texture.ply ] || { step "OpenMVS: texture"; TextureMesh scene_dense.mvs -m scene_dense_mesh_refine.ply -o scene_dense_mesh_refine_texture.mvs --resolution-level "$RES" "${common[@]}" >>"$log" 2>&1; }

step "Converting to GLB"
python3 -I -c '
import sys, numpy as np, trimesh
m = trimesh.load(sys.argv[1], process=False)
# COLMAP aligned frame is Y-down; glTF is Y-up: rotate 180 degrees about X.
m.apply_transform(trimesh.transformations.rotation_matrix(np.pi, [1, 0, 0]))
# trimesh writes no metallicFactor (glTF default = 1.0, fully metallic → dark) and a
# 0.4 grey baseColorFactor. A scan is matte and its texture already has the real color.
mat = m.visual.material.to_pbr()
mat.metallicFactor = 0.0
mat.roughnessFactor = 1.0
mat.baseColorFactor = [255, 255, 255, 255]
m.visual.material = mat
m.export(sys.argv[2]); print("faces:", len(m.faces) if hasattr(m, "faces") else "?")
' scene_dense_mesh_refine_texture.ply "$out/model.glb" | tee -a "$log"
step "DONE → $out/model.glb"
