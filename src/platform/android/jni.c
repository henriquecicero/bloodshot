// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

// The native methods of Core.java. All of them run on the main thread.

#include <jni.h>
#include <stdio.h>

#include "bloodshot.h"

// Enough for every reply of adapter.blood, which are ASCII only.
enum { REPLY_SIZE = 1024 };

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void)vm;
    (void)reserved;
    blood_thread_enter();
    return JNI_VERSION_1_6;
}

static void fail(JNIEnv *env, int32_t result) {
    char message[256];
    const char *trap = result == 0 ? blood_last_trap_msg() : NULL;
    snprintf(message, sizeof message, "result %d: %s", result, trap != NULL ? trap : "refused");
    (*env)->ThrowNew(env, (*env)->FindClass(env, "java/lang/IllegalStateException"), message);
}

static jstring to_java(JNIEnv *env, int32_t length, uint8_t *reply) {
    if (length <= 0) {
        fail(env, length);
        return NULL;
    }
    reply[length] = 0;
    return (*env)->NewStringUTF(env, (const char *)reply);
}

JNIEXPORT jlong JNICALL Java_com_puzzlezle_bloodshot_Core_start(
    JNIEnv *env, jclass type, jboolean pause_on_battery, jboolean pause_on_low_battery) {
    (void)type;
    uint64_t session = bloodshot_android_start(pause_on_battery, pause_on_low_battery);
    if (session == 0) fail(env, 0);
    return (jlong)session;
}

JNIEXPORT void JNICALL Java_com_puzzlezle_bloodshot_Core_end(JNIEnv *env, jclass type, jlong session) {
    (void)env;
    (void)type;
    bloodshot_android_end((uint64_t)session);
}

JNIEXPORT jstring JNICALL Java_com_puzzlezle_bloodshot_Core_deliver(
    JNIEnv *env, jclass type, jlong session, jint code, jlong value, jlong now_ms, jlong continuous_ms,
    jboolean locked, jint plugged, jint percent) {
    (void)type;
    uint8_t reply[REPLY_SIZE + 1];
    return to_java(env, bloodshot_android_deliver((uint64_t)session, code, (uint64_t)value, (uint64_t)now_ms,
        (uint64_t)continuous_ms, locked, plugged, percent, reply, REPLY_SIZE), reply);
}

JNIEXPORT jstring JNICALL Java_com_puzzlezle_bloodshot_Core_quitChoices(JNIEnv *env, jclass type) {
    (void)type;
    uint8_t reply[REPLY_SIZE + 1];
    return to_java(env, bloodshot_android_quit_choices(reply, REPLY_SIZE), reply);
}
