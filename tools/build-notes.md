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

## Ceres miniglog shim (COLMAP and OpenMVS)

Termux's Ceres 2.2 was built with miniglog, and its CMake target puts
`$PREFIX/include/ceres/internal/miniglog` on consumers' include path, which shadows real glog
(COLMAP fails in `util/logging.h`: "no member named 'GLOG_ERROR' in namespace 'google'").
Workaround: `~/src/cmake-shims/Ceres` = copy of `$PREFIX/lib/cmake/Ceres` with that one path
removed from `INTERFACE_INCLUDE_DIRECTORIES` in CeresTargets.cmake; pass `-DCeres_DIR=$HOME/src/cmake-shims/Ceres`.
(miniglog's classes are in the global namespace, not `google::`, so no link-time clash with glog.)

## COLMAP: sys/timeb.h

Bionic has no `<sys/timeb.h>` (PoissonRecon's MyMiscellany.h includes it). `~/src/compat/sys/timeb.h`
is a tiny ftime() via gettimeofday; added only to the `colmap_poisson_recon` target in
`src/thirdparty/PoissonRecon/CMakeLists.txt` (a global CXX flag would force a full rebuild).

## OpenMVS source patches (OpenCV 5 + bionic)

Termux only has OpenCV 5.1; OpenMVS 2.4.0 assumes 4.x. Patches in `~/src/openMVS`:
- `libs/Common/Types.inl`: skip OpenMVS's own `cv::DataType<unsigned>` and
  `DataType<uint64_t>` and the `normL2Sqr` back-ports when `CV_MAJOR_VERSION >= 5`
  (OpenCV 5 defines them; its minor-version checks mistook 5.1 for 4.1).
- `libs/Common/Log.cpp`: `++m_fileIn` on a `FILE*` used as a counter; bionic's FILE is
  incomplete, so step it through `char*` instead.
- `libs/Common/EventQueue.cpp`: `uint_t` is ambiguous with bionic's `sys/types.h`, so qualify `SEACAVE::uint_t`.
- Ceres miniglog shim also used: `-DCeres_DIR=$HOME/src/cmake-shims/Ceres`.
Note: uint64 Mats now use OpenCV 5's native CV_64U rather than OpenMVS's 64F mapping.
- vcglib (`~/src/vcglib`): clang 21 rejects `Allocator<T>::template IsValidHandle(...)` (no template
  arg list after `template`); dropped the `template` keyword (sed over `vcg/`).
- Boost zstd: Termux's libboost_iostreams is built without zstd, but OpenMVS uses
  `zstd_compressor`. Built Boost's own `src/zstd.cpp` (boostorg/iostreams) into
  `~/src/compat/boost-zstd/libboost_iostreams_zstd.a` and appended it with
  `-DCMAKE_CXX_STANDARD_LIBRARIES="$HOME/src/compat/boost-zstd/libboost_iostreams_zstd.a -lzstd"`.
- **Texture bug in OpenMVS 2.4.0 (fixed upstream on `develop`)**: `TImage::sample()` in
  `libs/Common/Types.inl` called `Sampler::Sample<INTERTYPE, INTERTYPE, ...>`, reading 8-bit RGB
  pixels as float triples, so seam-leveling colors were NaN/garbage and patch interiors came out
  black or neon. Fixed to `Sample<TYPE, INTERTYPE, ...>` like upstream. Found by checking the actual
  texture atlas of a test reconstruction, then instrumenting the CG solve (RHS was all NaN).

Patched OpenMVS tree is `~/src/openMVS` (`git diff` there shows all changes).

## Patches

`tools/patches/` holds `git diff`s of the three source trees, the timeb.h shim and the gflags/Ceres CMake shims (tarball), so the build can be redone from fresh clones.
