#include "bride.h"
#include <stdatomic.h>

static _Atomic(provider_observer) pull_observer;

void register_provider_observer(provider_observer observer) {
    atomic_store(&pull_observer, observer);
}

long long provider_pull(long long generation, int outcome) {
    provider_observer observer = atomic_load(&pull_observer);
    return observer == NULL ? 0 : observer(generation, outcome);
}

void (*release_object_func)(void *obj);

void (*free_string_func)(char *data);

int (*bind_home_func)(void *tun_interface, int fd, const char *key);

int bind_home(void *tun_interface, int fd, const char *key) {
    return bind_home_func != NULL && bind_home_func(tun_interface, fd, key);
}

int (*protect_func)(void *tun_interface, int fd);

char* (*resolve_process_func)(void *tun_interface,int protocol, const char *source, const char *target, int uid);

void (*result_func)(void *invoke_Interface, const char *data);

int protect(void *tun_interface, int fd) {
    return protect_func != NULL && protect_func(tun_interface, fd);
}

char* resolve_process(void *tun_interface, int protocol, const char *source, const char *target, int uid) {
    return resolve_process_func(tun_interface, protocol, source, target, uid);
}

void release_object(void *obj) {
    release_object_func(obj);
}

void free_string(char *data) {
    free_string_func(data);
}

void result(void *invoke_Interface, const char *data) {
    return result_func(invoke_Interface, data);
}
