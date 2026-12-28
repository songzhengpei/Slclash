#include "jni_helper.h"

#include <cstdlib>
#include <malloc.h>
#include <cstring>

static JavaVM *global_vm;

static jclass c_string;
static jmethodID m_new_string;
static jmethodID m_get_bytes;

void initialize_jni(JavaVM *vm, JNIEnv *env) {
    global_vm = vm;
    if (env == nullptr) {
        return;
    }

    const auto local_string = find_class("java/lang/String");
    if (local_string == nullptr || jni_catch_exception(env)) {
        return;
    }
    c_string = reinterpret_cast<jclass>(new_global(local_string));
    env->DeleteLocalRef(local_string);
    if (c_string == nullptr || jni_catch_exception(env)) {
        return;
    }
    m_new_string = find_method(c_string, "<init>", "([B)V");
    m_get_bytes = find_method(c_string, "getBytes", "()[B");
    jni_catch_exception(env);
}

JavaVM *global_java_vm() {
    return global_vm;
}

char *jni_get_string(JNIEnv *env, jstring str) {
    if (env == nullptr || str == nullptr) {
        return static_cast<char *>(calloc(1, 1));
    }
    const auto array = reinterpret_cast<jbyteArray>(env->CallObjectMethod(str, m_get_bytes));
    if (env->ExceptionCheck() || array == nullptr) {
        if (env->ExceptionCheck()) {
            env->ExceptionDescribe();
            env->ExceptionClear();
        }
        if (array != nullptr) {
            env->DeleteLocalRef(array);
        }
        return static_cast<char *>(calloc(1, 1));
    }
    const int length = env->GetArrayLength(array);
    if (length < 0) {
        env->DeleteLocalRef(array);
        return static_cast<char *>(calloc(1, 1));
    }
    const auto content = static_cast<char *>(malloc(static_cast<size_t>(length) + 1));
    if (content == nullptr) {
        env->DeleteLocalRef(array);
        return static_cast<char *>(calloc(1, 1));
    }
    env->GetByteArrayRegion(array, 0, length, reinterpret_cast<jbyte *>(content));
    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
        free(content);
        env->DeleteLocalRef(array);
        return static_cast<char *>(calloc(1, 1));
    }
    content[length] = 0;
    env->DeleteLocalRef(array);
    return content;
}

jstring jni_new_string(JNIEnv *env, const char *str) {
    if (env == nullptr || str == nullptr) {
        return nullptr;
    }
    const auto length = static_cast<jsize>(strlen(str));
    const auto array = env->NewByteArray(length);
    if (array == nullptr || env->ExceptionCheck()) {
        if (env->ExceptionCheck()) {
            env->ExceptionDescribe();
            env->ExceptionClear();
        }
        if (array != nullptr) {
            env->DeleteLocalRef(array);
        }
        return nullptr;
    }
    env->SetByteArrayRegion(array, 0, length, reinterpret_cast<const jbyte *>(str));
    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
        env->DeleteLocalRef(array);
        return nullptr;
    }
    const auto result = reinterpret_cast<jstring>(env->NewObject(c_string, m_new_string, array));
    env->DeleteLocalRef(array);
    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
        if (result != nullptr) {
            env->DeleteLocalRef(result);
        }
        return nullptr;
    }
    return result;
}

int jni_catch_exception(JNIEnv *env) {
    if (env == nullptr) {
        return 0;
    }
    const int result = env->ExceptionCheck();
    if (result) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }
    return result;
}

void jni_attach_thread(scoped_jni *jni) {
    if (jni == nullptr) {
        return;
    }
    jni->env = nullptr;
    jni->require_release = 0;
    JavaVM *vm = global_java_vm();
    if (vm == nullptr) {
        return;
    }
    if (vm->GetEnv(reinterpret_cast<void **>(&jni->env), JNI_VERSION_1_6) == JNI_OK) {
        jni->require_release = 0;
        return;
    }
    if (vm->AttachCurrentThread(&jni->env, nullptr) != JNI_OK) {
        jni->env = nullptr;
        jni->require_release = 0;
        return;
    }
    jni->require_release = 1;
}

void jni_detach_thread(const scoped_jni *env) {
    JavaVM *vm = global_java_vm();
    if (vm != nullptr && env != nullptr && env->require_release) {
        vm->DetachCurrentThread();
    }
}

void release_string(char **str) {
    free(*str);
}
