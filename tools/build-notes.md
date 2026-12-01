# Building the photogrammetry tools on Termux (Fathom, 2026-12-01)

Sources live in `~/src`. Installed into `$PREFIX`.

## Dependencies

```
pkg install exiftool cgal freeimage suitesparse suitesparse-static python-pillow \
  python-scipy python-opencv-python assimp
pip install trimesh
```

- **METIS** isn't packaged: built GKlib + METIS from KarypisLab git (`make config prefix=$PREFIX cc=clang`,
  METIS with `shared=1 gklib_path=$PREFIX`, IDXTYPEWIDTH 32).
- **nanoflann** (for OpenMVS) isn't packaged: header-only, v1.7.1 `cmake --install`.
- **Eigen**: use the copy Ceres was built with: `-DEigen3_DIR=$PREFIX/opt/eigen3/share/eigen3/cmake`.
- **suitesparse** CMake config references static libs, so `suitesparse-static` is needed.
- **gflags** CMake config references `libgflags.a`, which Termux doesn't ship (no static package).
  Workaround: `~/src/cmake-shims/gflags` = copy of `$PREFIX/lib/cmake/gflags` with the static
  import checks removed and `_IMPORT_PREFIX` hard-set to `$PREFIX`; pass `-Dgflags_DIR=...`.
  Disabling gflags outright breaks glog's headers (glog is built with gflags).

## COLMAP 4.2.1

```
cmake .. -GNinja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$PREFIX \
  -DCUDA_ENABLED=OFF -DGUI_ENABLED=OFF -DOPENGL_ENABLED=OFF -DONNX_ENABLED=OFF \
  -DIPO_ENABLED=OFF -DCCACHE_ENABLED=OFF -DTESTS_ENABLED=OFF -DDOWNLOAD_ENABLED=OFF \
  -DEigen3_DIR=$PREFIX/opt/eigen3/share/eigen3/cmake -Dgflags_DIR=$HOME/src/cmake-shims/gflags
ninja -j3   # RAM: Fathom has ~7 GB and the desktop uses most of it
```

No CUDA means no COLMAP dense stereo (patch_match_stereo is CUDA only); OpenMVS does dense instead.

## OpenMVS 2.4.0

VCG from `https://github.com/cdcseacave/VCG` (default branch).

```
cmake .. -GNinja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$PREFIX \
  -DVCG_ROOT=$HOME/src/vcglib -DOpenMVS_USE_CUDA=OFF -DOpenMVS_USE_PYTHON=OFF \
  -DOpenMVS_BUILD_VIEWER=OFF -DOpenMVS_ENABLE_IPO=OFF \
  -DEigen3_DIR=$PREFIX/opt/eigen3/share/eigen3/cmake -Dgflags_DIR=$HOME/src/cmake-shims/gflags
ninja -j3
```

SSE is disabled automatically on ARM.
