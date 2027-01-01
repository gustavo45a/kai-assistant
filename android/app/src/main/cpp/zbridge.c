/*
 * Puente JNI entre la app (Kotlin) y el motor Z. Este archivo no contiene código del motor:
 * solo llama a su API pública (z_for_ia_*). Sin el motor (ZYNOOX_HAS_Z sin definir) todas las
 * funciones responden "no disponible".
 */
#include <jni.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <stdatomic.h>

#define JNI_FN(name) Java_com_tuproyecto_kai_kai_1app_ZEngine_##name

#ifdef ZYNOOX_HAS_Z
#ifndef ZYNOOX_Z_KIND
#define ZYNOOX_Z_KIND 1
#endif
#include <omp.h>
#include <stdatomic.h>
#include "z_for_ia.h"
#if ZYNOOX_Z_KIND == 2
extern void z_for_ia_set_context(int n);
extern void z_for_ia_set_threads(int n);
#endif
#ifdef ZYNOOX_HAS_ZIMAGE
#include "zia_image.h"
#endif

static z_engine_context *g_ctx = NULL;
static atomic_int g_stop = 0;

typedef struct {
  JNIEnv *env;
  jobject listener;
  jmethodID on_token;
} CallbackState;

/* Cada pieza se entrega como bytes (no como String): un token puede traer medio carácter UTF-8
 * y NewStringUTF abortaría la app con CheckJNI. Kotlin las une y decodifica. */
static int on_token(int token_id, const char *piece, void *user) {
  (void)token_id;
  CallbackState *st = (CallbackState *)user;
  if (atomic_load(&g_stop)) return 1;
  size_t n = piece ? strlen(piece) : 0;
  if (n == 0) return 0;
  jbyteArray arr = (*st->env)->NewByteArray(st->env, (jsize)n);
  if (!arr) return 1;
  (*st->env)->SetByteArrayRegion(st->env, arr, 0, (jsize)n, (const jbyte *)piece);
  jboolean stop = (*st->env)->CallBooleanMethod(st->env, st->listener, st->on_token, arr);
  (*st->env)->DeleteLocalRef(st->env, arr);
  if ((*st->env)->ExceptionCheck(st->env)) {
    (*st->env)->ExceptionClear(st->env);
    return 1;
  }
  return stop ? 1 : 0;
}
#endif

JNIEXPORT jboolean JNICALL JNI_FN(nativeAvailable)(JNIEnv *env, jclass cls) {
  (void)env; (void)cls;
#ifdef ZYNOOX_HAS_Z
  return JNI_TRUE;
#else
  return JNI_FALSE;
#endif
}

/* 0: sin motor; 1: motor anterior (solo ChatML); 2: motor portable (Llama, Qwen, DeepSeek). */
JNIEXPORT jint JNICALL JNI_FN(nativeKind)(JNIEnv *env, jclass cls) {
  (void)env; (void)cls;
#ifdef ZYNOOX_HAS_Z
  return ZYNOOX_Z_KIND;
#else
  return 0;
#endif
}

JNIEXPORT jboolean JNICALL JNI_FN(nativeLoad)(JNIEnv *env, jclass cls, jstring path, jint threads, jint contextSize) {
  (void)cls;
#ifdef ZYNOOX_HAS_Z
  if (!path) return JNI_FALSE;
  if (g_ctx) { z_for_ia_free(g_ctx); g_ctx = NULL; }
  if (threads > 0) omp_set_num_threads(threads);
#if ZYNOOX_Z_KIND == 2
  if (contextSize > 0) z_for_ia_set_context(contextSize);
#endif
  const char *p = (*env)->GetStringUTFChars(env, path, NULL);
  if (!p) return JNI_FALSE;
  g_ctx = z_for_ia_init(p);
  (*env)->ReleaseStringUTFChars(env, path, p);
  return g_ctx ? JNI_TRUE : JNI_FALSE;
#else
  (void)env; (void)path; (void)threads; (void)contextSize;
  return JNI_FALSE;
#endif
}

/* Devuelve el número de tokens generados, o -1 si falló. Bloquea: Kotlin la llama en un hilo aparte. */
JNIEXPORT jint JNICALL JNI_FN(nativeGenerate)(JNIEnv *env, jclass cls, jstring prompt, jfloat temperature, jint topK,
                                              jfloat topP, jfloat repeatPenalty, jint maxTokens, jobject listener) {
  (void)cls;
#ifdef ZYNOOX_HAS_Z
  if (!g_ctx || !prompt || !listener) return -1;
  jclass lc = (*env)->GetObjectClass(env, listener);
  jmethodID mid = (*env)->GetMethodID(env, lc, "onToken", "([B)Z");
  if (!mid) return -1;

  z_engine_options o;
  memset(&o, 0, sizeof(o));
  o.memory_mode = Z_MEM_MODE_PERFORMANCE;
  o.temperature = temperature;
  o.top_k = topK;
  o.top_p = topP;
  o.min_p = 0.05f;
  o.repeat_penalty = repeatPenalty;
  o.max_gen_tokens = maxTokens;
  z_for_ia_set_options(g_ctx, &o);

  const char *p = (*env)->GetStringUTFChars(env, prompt, NULL);
  if (!p) return -1;
  atomic_store(&g_stop, 0);
  CallbackState st = {env, listener, mid};
  int n = z_for_ia_forward_streaming(g_ctx, p, on_token, &st);
  (*env)->ReleaseStringUTFChars(env, prompt, p);
  return n;
#else
  (void)env; (void)prompt; (void)temperature; (void)topK; (void)topP; (void)repeatPenalty; (void)maxTokens; (void)listener;
  return -1;
#endif
}

JNIEXPORT void JNICALL JNI_FN(nativeStop)(JNIEnv *env, jclass cls) {
  (void)env; (void)cls;
#ifdef ZYNOOX_HAS_Z
  atomic_store(&g_stop, 1);
#endif
}

JNIEXPORT void JNICALL JNI_FN(nativeFree)(JNIEnv *env, jclass cls) {
  (void)env; (void)cls;
#ifdef ZYNOOX_HAS_Z
  if (g_ctx) { z_for_ia_free(g_ctx); g_ctx = NULL; }
#endif
}

/* ---------------------------------------------------------------------------------------------
 * Generación de imágenes (Z Imagen). Sin ZYNOOX_HAS_ZIMAGE todo responde "no disponible".
 * ------------------------------------------------------------------------------------------- */
#define JNI_IMG(name) Java_com_tuproyecto_kai_kai_1app_ZEngine_##name

JNIEXPORT jboolean JNICALL JNI_IMG(nativeImageAvailable)(JNIEnv *env, jclass cls) {
  (void)env; (void)cls;
#ifdef ZYNOOX_HAS_ZIMAGE
  return JNI_TRUE;
#else
  return JNI_FALSE;
#endif
}

#ifdef ZYNOOX_HAS_ZIMAGE
static atomic_int g_img_cancel = 0;
typedef struct { JNIEnv *env; jobject listener; jmethodID on_progress; } ImgState;

static int img_progress(void *user, int step, int total, const char *msg) {
  ImgState *st = (ImgState *)user;
  if (atomic_load(&g_img_cancel)) return 1;
  jstring js = (*st->env)->NewStringUTF(st->env, msg ? msg : "");
  jboolean cancel = (*st->env)->CallBooleanMethod(st->env, st->listener, st->on_progress, step, total, js);
  (*st->env)->DeleteLocalRef(st->env, js);
  if ((*st->env)->ExceptionCheck(st->env)) { (*st->env)->ExceptionClear(st->env); return 1; }
  return cancel ? 1 : 0;
}
#endif

JNIEXPORT jboolean JNICALL JNI_IMG(nativeImageLoad)(JNIEnv *env, jclass cls, jstring dir, jint threads) {
  (void)cls;
#ifdef ZYNOOX_HAS_ZIMAGE
  if (!dir) return JNI_FALSE;
  z_image_free();
  if (threads > 0) z_image_set_threads(threads);
  const char *p = (*env)->GetStringUTFChars(env, dir, NULL);
  if (!p) return JNI_FALSE;
  int ok = z_image_init(p);
  (*env)->ReleaseStringUTFChars(env, dir, p);
  return ok ? JNI_TRUE : JNI_FALSE;
#else
  (void)env; (void)dir; (void)threads;
  return JNI_FALSE;
#endif
}

/* Devuelve size*size*3 bytes RGB, o null si falló o se canceló. */
JNIEXPORT jbyteArray JNICALL JNI_IMG(nativeImageGenerate)(JNIEnv *env, jclass cls, jstring prompt, jint size, jint steps,
                                                          jlong seed, jobject listener) {
  (void)cls;
#ifdef ZYNOOX_HAS_ZIMAGE
  if (!prompt || !listener || size < 128 || size > 1024) return NULL;
  jclass lc = (*env)->GetObjectClass(env, listener);
  jmethodID mid = (*env)->GetMethodID(env, lc, "onProgress", "(IILjava/lang/String;)Z");
  if (!mid) return NULL;
  const char *p = (*env)->GetStringUTFChars(env, prompt, NULL);
  if (!p) return NULL;
  size_t n = (size_t)size * size * 3;
  unsigned char *buf = (unsigned char *)malloc(n);
  if (!buf) { (*env)->ReleaseStringUTFChars(env, prompt, p); return NULL; }
  atomic_store(&g_img_cancel, 0);
  ImgState st = {env, listener, mid};
  int ok = z_image_generate(p, size, steps, (unsigned long long)seed, img_progress, &st, buf);
  (*env)->ReleaseStringUTFChars(env, prompt, p);
  jbyteArray out = NULL;
  if (ok) {
    out = (*env)->NewByteArray(env, (jsize)n);
    if (out) (*env)->SetByteArrayRegion(env, out, 0, (jsize)n, (const jbyte *)buf);
  }
  free(buf);
  return out;
#else
  (void)env; (void)prompt; (void)size; (void)steps; (void)seed; (void)listener;
  return NULL;
#endif
}

JNIEXPORT void JNICALL JNI_IMG(nativeImageCancel)(JNIEnv *env, jclass cls) {
  (void)env; (void)cls;
#ifdef ZYNOOX_HAS_ZIMAGE
  atomic_store(&g_img_cancel, 1);
#endif
}

JNIEXPORT void JNICALL JNI_IMG(nativeImageFree)(JNIEnv *env, jclass cls) {
  (void)env; (void)cls;
#ifdef ZYNOOX_HAS_ZIMAGE
  z_image_free();
#endif
}
