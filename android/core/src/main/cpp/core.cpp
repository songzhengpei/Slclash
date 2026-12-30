#include <jni.h>

#ifdef LIBCLASH

#include "jni_helper.h"
#include "libclash.h"
#include "bride.h"

#include <cstdlib>
#include <cstring>
#include <unistd.h>

extern "C"
JNIEXPORT jboolean JNICALL
Java_com_follow_clash_core_Core_startTun(JNIEnv *env, jobject thiz, jint fd, jobject cb,
                                         jstring stack, jstring address, jstring dns) {
    if (cb == nullptr || stack == nullptr || address == nullptr || dns == nullptr) {
        close(fd);
        return JNI_FALSE;
    }
    const auto interface = new_global(cb);
    if (interface == nullptr || jni_catch_exception(env)) {
        close(fd);
        return JNI_FALSE;
    }
    return startTUN(interface, fd, get_string(stack), get_string(address), get_string(dns))
           ? JNI_TRUE : JNI_FALSE;
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_stopTun(JNIEnv *env, jobject thiz) {
    stopTun();
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_forceGC(JNIEnv *env, jobject thiz) {
    forceGC();
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_updateDNS(JNIEnv *env, jobject thiz, jstring dns,
                                         jboolean network_changed,
                                         jstring default_interface,
                                         jstring default_gateway) {
    updateDns(
            dns == nullptr ? nullptr : get_string(dns),
            network_changed == JNI_TRUE,
            default_interface == nullptr ? nullptr : get_string(default_interface),
            default_gateway == nullptr ? nullptr : get_string(default_gateway)
    );
}

static void throw_runtime_exception(JNIEnv *env, const char *message) {
    if (env == nullptr) return;
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
    }
    const auto cls = env->FindClass("java/lang/RuntimeException");
    if (cls != nullptr) {
        env->ThrowNew(cls, message);
        env->DeleteLocalRef(cls);
    }
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_invokeAction(JNIEnv *env, jobject thiz, jstring data, jobject cb) {
    if (data == nullptr || cb == nullptr) {
        throw_runtime_exception(env, "invokeAction requires non-null data and callback");
        return;
    }
    const auto interface = new_global(cb);
    if (interface == nullptr || jni_catch_exception(env)) {
        if (interface != nullptr) del_global(interface);
        throw_runtime_exception(env, "invokeAction failed to retain callback reference");
        return;
    }
    invokeAction(interface, get_string(data));
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_setEventListener(JNIEnv *env, jobject thiz, jobject cb) {
    if (cb != nullptr) {
        const auto interface = new_global(cb);
        if (interface == nullptr || jni_catch_exception(env)) return;
        setEventListener(interface);
    } else {
        setEventListener(nullptr);
    }
}

static jstring to_traffic_jstring(JNIEnv *env, char *traffic) {
    if (traffic == nullptr) {
        return new_string("");
    }
    jstring result = new_string(traffic);
    free_string(traffic);
    return result != nullptr ? result : new_string("");
}

extern "C"
JNIEXPORT jstring JNICALL
Java_com_follow_clash_core_Core_getTraffic(JNIEnv *env, jobject thiz,
                                           const jboolean only_statistics_proxy) {
    return to_traffic_jstring(env, getTraffic(only_statistics_proxy));
}

extern "C"
JNIEXPORT jstring JNICALL
Java_com_follow_clash_core_Core_getTotalTraffic(JNIEnv *env, jobject thiz,
                                                const jboolean only_statistics_proxy) {
    return to_traffic_jstring(env, getTotalTraffic(only_statistics_proxy));
}

extern "C"
JNIEXPORT jstring JNICALL
Java_com_follow_clash_core_Core_getTrafficSnapshot(JNIEnv *env, jobject thiz,
                                                   const jboolean only_statistics_proxy) {
    return to_traffic_jstring(env, getTrafficSnapshot(only_statistics_proxy));
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_suspended(JNIEnv *env, jobject thiz, jboolean suspended) {
    suspend(suspended);
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_quickSetup(JNIEnv *env, jobject thiz, jstring init_params_string,
                                           jstring setup_params_string, jobject cb) {
    if (init_params_string == nullptr || setup_params_string == nullptr || cb == nullptr) {
        throw_runtime_exception(env, "quickSetup requires non-null params and callback");
        return;
    }
    const auto interface = new_global(cb);
    if (interface == nullptr || jni_catch_exception(env)) {
        if (interface != nullptr) del_global(interface);
        throw_runtime_exception(env, "quickSetup failed to retain callback reference");
        return;
    }
    quickSetup(interface, get_string(init_params_string), get_string(setup_params_string));
}


#ifdef SLCLASH_HOME_WIFI
static jmethodID m_bind_home;

static int bind_home_impl(void *cb, int fd, const char *key) {
    if (!cb || !key || !m_bind_home) return 0;
    ATTACH_JNI();
    if (env == nullptr) return 0;
    const auto value = new_string(key);
    if (jni_catch_exception(env) || !value) return 0;
    const auto bound = env->CallBooleanMethod(static_cast<jobject>(cb), m_bind_home, fd, value);
    env->DeleteLocalRef(value);
    return !jni_catch_exception(env) && bound == JNI_TRUE;
}
#endif

static jmethodID m_tun_interface_protect;
static jmethodID m_tun_interface_resolve_process;
static jmethodID m_invoke_interface_result;


static void release_jni_object_impl(void *obj) {
    if (obj == nullptr) return;
    ATTACH_JNI();
    if (env == nullptr) return;
    del_global(static_cast<jobject>(obj));
    jni_catch_exception(env);
}

static void free_string_impl(char *str) {
    free(str);
}

static int call_tun_interface_protect_impl(void *tun_interface, const int fd) {
    if (tun_interface == nullptr || m_tun_interface_protect == nullptr) return 0;
    ATTACH_JNI();
    if (env == nullptr) return 0;
    const auto protected_socket = env->CallBooleanMethod(static_cast<jobject>(tun_interface),
                                                         m_tun_interface_protect,
                                                         fd);
    return !jni_catch_exception(env) && protected_socket == JNI_TRUE;
}

static char *
call_tun_interface_resolve_process_impl(void *tun_interface, const int protocol,
                                        const char *source,
                                        const char *target,
                                        const int uid) {
    if (tun_interface == nullptr || m_tun_interface_resolve_process == nullptr ||
        source == nullptr || target == nullptr) {
        return strdup("");
    }
    ATTACH_JNI();
    if (env == nullptr) {
        return strdup("");
    }
    const auto j_source = new_string(source);
    const auto j_target = new_string(target);
    if (j_source == nullptr || j_target == nullptr || jni_catch_exception(env)) {
        if (j_source != nullptr) env->DeleteLocalRef(j_source);
        if (j_target != nullptr) env->DeleteLocalRef(j_target);
        return strdup("");
    }
    const auto packageName = reinterpret_cast<jstring>(env->CallObjectMethod(
            static_cast<jobject>(tun_interface),
            m_tun_interface_resolve_process,
            protocol,
            j_source,
            j_target,
            uid));
    if (jni_catch_exception(env)) {
        env->DeleteLocalRef(j_source);
        env->DeleteLocalRef(j_target);
        return strdup("");
    }
    char *result;
    if (packageName != nullptr) {
        result = get_string(packageName);
        env->DeleteLocalRef(packageName);
    } else {
        result = static_cast<char *>(malloc(1));
        if (result != nullptr) {
            result[0] = 0;
        }
    }
    env->DeleteLocalRef(j_source);
    env->DeleteLocalRef(j_target);
    return result;
}

static void call_invoke_interface_result_impl(void *invoke_interface, const char *data) {
    if (invoke_interface == nullptr || m_invoke_interface_result == nullptr || data == nullptr) return;
    ATTACH_JNI();
    if (env == nullptr) return;
    const auto j_data = new_string(data);
    if (j_data == nullptr || jni_catch_exception(env)) {
        if (j_data != nullptr) env->DeleteLocalRef(j_data);
        return;
    }
    env->CallVoidMethod(static_cast<jobject>(invoke_interface),
                        m_invoke_interface_result,
                        j_data);
    jni_catch_exception(env);
    env->DeleteLocalRef(j_data);
}

#ifdef SLCLASH_PROVIDER_OBSERVER
static JavaVM *pull_vm;
static jclass pull_class;
static jmethodID pull_method;

// This path is optional. An unavailable VM, failed thread attachment or
// diagnostic exception must never abort a scheduled provider refresh.
static long long observe_provider_pull(long long generation, int outcome) {
    if (pull_vm == nullptr) return 0;
    JNIEnv *env = nullptr;
    const auto status = pull_vm->GetEnv(reinterpret_cast<void **>(&env), JNI_VERSION_1_6);
    if (status == JNI_EDETACHED) {
        if (pull_vm->AttachCurrentThread(&env, nullptr) != JNI_OK || env == nullptr) return 0;
    } else if (status != JNI_OK || env == nullptr || env->ExceptionCheck()) {
        return 0;
    }
    jlong token = env->CallStaticLongMethod(pull_class, pull_method,
                                             static_cast<jlong>(generation),
                                             static_cast<jint>(outcome));
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        token = 0;
    }
    if (status == JNI_EDETACHED) pull_vm->DetachCurrentThread();
    return token;
}

static void setup_provider_observer(JavaVM *vm, JNIEnv *env) {
    const auto cls = env->FindClass("com/follow/clash/ProviderPullDiagnostics");
    if (cls == nullptr || env->ExceptionCheck()) return;
    const auto enabled = env->GetStaticMethodID(cls, "available", "()Z");
    if (enabled == nullptr || env->ExceptionCheck()) return;
    if (env->CallStaticBooleanMethod(cls, enabled) != JNI_TRUE || env->ExceptionCheck()) return;
    pull_method = env->GetStaticMethodID(cls, "pull", "(JI)J");
    if (pull_method == nullptr || env->ExceptionCheck()) return;
    pull_class = reinterpret_cast<jclass>(env->NewGlobalRef(cls));
    if (pull_class == nullptr || env->ExceptionCheck()) return;
    pull_vm = vm;
    register_provider_observer(&observe_provider_pull);
}
#endif

extern "C"
JNIEXPORT jint JNICALL
JNI_OnLoad(JavaVM *vm, void *) {
    JNIEnv *env = nullptr;
    if (vm->GetEnv(reinterpret_cast<void **>(&env), JNI_VERSION_1_6) != JNI_OK) {
        return JNI_ERR;
    }

    initialize_jni(vm, env);

    const auto c_tun_interface = find_class("com/follow/clash/core/TunInterface");
    if (c_tun_interface == nullptr || jni_catch_exception(env)) return JNI_ERR;

    const auto c_invoke_interface = find_class("com/follow/clash/core/InvokeInterface");
    if (c_invoke_interface == nullptr || jni_catch_exception(env)) return JNI_ERR;

    m_tun_interface_protect = find_method(c_tun_interface, "protect", "(I)Z");
    m_tun_interface_resolve_process = find_method(c_tun_interface, "resolverProcess",
                                                  "(ILjava/lang/String;Ljava/lang/String;I)Ljava/lang/String;");
    m_invoke_interface_result = find_method(c_invoke_interface, "onResult",
                                            "(Ljava/lang/String;)V");

    if (jni_catch_exception(env) || m_tun_interface_protect == nullptr ||
        m_tun_interface_resolve_process == nullptr ||
        m_invoke_interface_result == nullptr) {
        return JNI_ERR;
    }


#ifdef SLCLASH_HOME_WIFI
    m_bind_home = find_method(c_tun_interface, "bindHome", "(ILjava/lang/String;)Z");
    if (jni_catch_exception(env) || !m_bind_home) return JNI_ERR;
    bind_home_func = &bind_home_impl;
#endif
    protect_func = &call_tun_interface_protect_impl;
    resolve_process_func = &call_tun_interface_resolve_process_impl;
    result_func = &call_invoke_interface_result_impl;
    release_object_func = &release_jni_object_impl;
    free_string_func = &free_string_impl;

#ifdef SLCLASH_PROVIDER_OBSERVER
    setup_provider_observer(vm, env);
    if (env->ExceptionCheck()) env->ExceptionClear();
#endif

    return JNI_VERSION_1_6;
}
#else
extern "C"
JNIEXPORT jboolean JNICALL
Java_com_follow_clash_core_Core_startTun(JNIEnv *env, jobject thiz, jint fd, jobject cb,
                                         jstring stack, jstring address, jstring dns) {
    return JNI_FALSE;
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_stopTun(JNIEnv *env, jobject thiz) {
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_invokeAction(JNIEnv *env, jobject thiz, jstring data, jobject cb) {
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_forceGC(JNIEnv *env, jobject thiz) {
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_updateDNS(JNIEnv *env, jobject thiz, jstring dns,
                                         jboolean network_changed,
                                         jstring default_interface,
                                         jstring default_gateway) {
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_setEventListener(JNIEnv *env, jobject thiz, jobject cb) {
}

extern "C"
JNIEXPORT jstring JNICALL
Java_com_follow_clash_core_Core_getTraffic(JNIEnv *env, jobject thiz,
                                           const jboolean only_statistics_proxy) {
    return nullptr;
}
extern "C"
JNIEXPORT jstring JNICALL
Java_com_follow_clash_core_Core_getTotalTraffic(JNIEnv *env, jobject thiz,
                                                const jboolean only_statistics_proxy) {
    return nullptr;
}

extern "C"
JNIEXPORT jstring JNICALL
Java_com_follow_clash_core_Core_getTrafficSnapshot(JNIEnv *env, jobject thiz,
                                                   const jboolean only_statistics_proxy) {
    return nullptr;
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_suspended(JNIEnv *env, jobject thiz, jboolean suspended) {
}

extern "C"
JNIEXPORT void JNICALL
Java_com_follow_clash_core_Core_quickSetup(JNIEnv *env, jobject thiz, jstring init_params_string,
                                           jstring setup_params_string, jobject cb) {
}
#endif
