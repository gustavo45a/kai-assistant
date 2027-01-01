cmake_minimum_required(VERSION 3.22)
project(zynoox_z C)

# El motor Z es código propietario (NDA): NO está en este repositorio. El CI lo clona de un repo
# privado en ./z-engine justo antes de compilar. Sin esa carpeta (compilación local, forks) se
# genera una librería vacía que se declara "no disponible" y la app usa llama.cpp.
set(Z_DIR ${CMAKE_CURRENT_SOURCE_DIR}/z-engine)

if(ANDROID_ABI STREQUAL "arm64-v8a" AND EXISTS ${Z_DIR}/zia_kernel/zia_engine.c)
  # Motor Z portable (zia): Llama, Qwen y DeepSeek. Es el preferido.
  add_library(zynoox_z SHARED zbridge.c ${Z_DIR}/zia_kernel/zia_engine.c)
  target_include_directories(zynoox_z PRIVATE ${Z_DIR}/zynoox_sdk/include ${Z_DIR}/zia_kernel)
  target_compile_definitions(zynoox_z PRIVATE ZYNOOX_HAS_Z=1 ZYNOOX_Z_KIND=2 NDEBUG)
  # Generación de imágenes (SD-Turbo) del mismo motor, si el repo privado ya la trae.
  if(EXISTS ${Z_DIR}/zia_kernel/zia_image.c)
    target_sources(zynoox_z PRIVATE ${Z_DIR}/zia_kernel/zia_image.c)
    target_compile_definitions(zynoox_z PRIVATE ZYNOOX_HAS_ZIMAGE=1)
  endif()
  target_compile_options(zynoox_z PRIVATE -O3 -march=armv8-a -fopenmp -fvisibility=hidden
                         -ffunction-sections -fdata-sections -g0 -Wno-unknown-pragmas)
  target_link_options(zynoox_z PRIVATE -fopenmp -static-openmp -Wl,--gc-sections -Wl,--strip-all
                      -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384)
  target_link_libraries(zynoox_z log m)
elseif(ANDROID_ABI STREQUAL "arm64-v8a" AND EXISTS ${Z_DIR}/z_engine.c)
  # Motor Z anterior (solo ChatML/Qwen): respaldo si el repo privado aún no trae zia_engine.c.
  add_library(zynoox_z SHARED zbridge.c ${Z_DIR}/z_engine.c ${Z_DIR}/z_telemetry.c)
  target_include_directories(zynoox_z PRIVATE ${Z_DIR} ${Z_DIR}/zynoox_sdk/include)
  target_compile_definitions(zynoox_z PRIVATE Z_ENGINE_NO_MAIN ZYNOOX_STATIC ZYNOOX_HAS_Z=1 ZYNOOX_Z_KIND=1 NDEBUG)
  # armv8-a base (NEON sí, FP16 aritmético no): corre en cualquier arm64, no solo en los recientes.
  target_compile_options(zynoox_z PRIVATE -O3 -march=armv8-a -fopenmp -fvisibility=hidden
                         -ffunction-sections -fdata-sections -g0)
  target_link_options(zynoox_z PRIVATE -fopenmp -static-openmp -Wl,--gc-sections -Wl,--strip-all
                      -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384)
  target_link_libraries(zynoox_z log m)
else()
  add_library(zynoox_z SHARED zbridge.c)
  target_compile_options(zynoox_z PRIVATE -O2 -fvisibility=hidden)
  target_link_options(zynoox_z PRIVATE -Wl,-z,max-page-size=16384)
endif()
