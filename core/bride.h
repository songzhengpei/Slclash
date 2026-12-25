#pragma once

#include <stdlib.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SLCLASH_PROVIDER_OBSERVER 1
typedef long long (*provider_observer)(long long generation, int outcome);
extern void register_provider_observer(provider_observer observer);
extern long long provider_pull(long long generation, int outcome);

extern void (*release_object_func)(void *obj);

extern void (*free_string_func)(char *data);

#define SLCLASH_HOME_WIFI 1
extern int (*bind_home_func)(void *tun_interface, int fd, const char *key);
extern int bind_home(void *tun_interface, int fd, const char *key);

extern int (*protect_func)(void *tun_interface, int fd);

extern char* (*resolve_process_func)(void *tun_interface, int protocol, const char *source, const char *target, int uid);

extern void (*result_func)(void *invoke_Interface, const char *data);

extern int protect(void *tun_interface, int fd);

extern char* resolve_process(void *tun_interface, int protocol, const char *source, const char *target, int uid);

extern void release_object(void *obj);

extern void free_string(char *data);

extern void result(void *invoke_Interface,  const char *data);

#ifdef __cplusplus
}
#endif
