# BattleBrian

A 2.5D fighting game (3D characters, 2D arena plane) starring Brian, Jazzy and friends,
scanned from real life.

Started 2026-12-01 on Fathom (Quest 3, Termux).

**Scan Day checklist:** https://drakfyre.github.io/BattleBrian/ (how to shoot people,
set up a Windows PC, and run the scripts). Download the Windows script directly:
https://drakfyre.github.io/BattleBrian/recon.ps1

## Pipeline

1. **Capture** (phones). See [CAPTURE.md](CAPTURE.md). This step decides scan quality more than any software.
2. **Sparse reconstruction**: COLMAP works out where each photo was taken (CPU only, no CUDA here).
3. **Dense reconstruction + mesh + texture**: OpenMVS (`DensifyPointCloud` → `ReconstructMesh` →
   `RefineMesh` → `TextureMesh`), CPU only. Expect hours per person on Fathom.
   Wrapper: `tools/recon.sh <photos-or-video> <out-dir>`.
4. **Cleanup** in Blender 5.2 (`~/bin/blender-gpu`): cut the floor/background, fill holes,
   decimate to a game-friendly mesh (~20-40k tris), bake the texture onto it.
   Faces, hands and hair usually need fixing or light stylizing.
5. **Rigging**: a humanoid skeleton (Rigify or a simple game rig) with automatic weights, checked by hand.
6. **Moves**:
   - Record in VR: head + both hands from the Quest (Godot/OpenXR recorder), retargeted with IK onto the rig.
   - Feet: puppeteer them with the controllers, or Claude keyframes them.
   - Claude can also hand-author moves (punches, kicks, specials, idles, hit reactions).
7. **Game**: Godot (Compatibility renderer), side-view fighter, runs on Quest and desktop/phone.

## Plan B for scans

Free phone apps that reconstruct in the cloud (KIRI Engine, RealityScan, Polycam) often beat a
local CPU pipeline on people and export GLB/OBJ. If a scan from them looks better, it drops straight into
step 4. Both tracks can run side by side.

## Layout

- `scans/<name>/` raw photos/videos + reconstruction output (large; not committed)
- `characters/<name>/` cleaned, rigged game-ready models
- `moves/` recorded and authored animations
- `tools/recon.sh` pipeline for Termux/Linux; `tools/windows/recon.ps1` for Windows (official COLMAP/OpenMVS builds, NVIDIA GPU if present)
- `page/` Scan Day page source; `python3 page/build_page.py` builds `docs/` (GitHub Pages) and the artifact copy
- `docs/` the published GitHub Pages site (generated, don't edit by hand)

## Tools installed on Fathom (2026-12-01)

- COLMAP 4.2.1 (`colmap`) and OpenMVS 2.4.0 (`$PREFIX/bin/OpenMVS/*`), built from source in `~/src`
  with several Termux/OpenCV 5 patches plus one upstream texture-bug fix (see `tools/build-notes.md`)
- exiftool, ffmpeg, ImageMagick, OpenCV (Python), trimesh, scipy, Pillow, CGAL, assimp
- Blender 5.2 (already there), Godot 4.7

## Verified (2026-12-01)

`tools/testdata/make_testset.py` renders a textured test object from 26 angles (headless Blender).
`tools/recon.sh scans/_testobject2/images scans/_testobject3 --fast` → all 26 cameras placed
(0.28 px error), upright, 36k-face textured GLB in ~11 min on Fathom (3 threads).
Lesson from the first try: smooth low-contrast surfaces gave ~177 features/image and COLMAP
couldn't start at all; crisp texture gave ~4,400. Same reason CAPTURE.md says no plain clothes.
