// Both engines are one Go program so the app holds one Go runtime (two crash at launch).
#ifndef VYSE_USENET_ENGINE_H
#define VYSE_USENET_ENGINE_H

#ifdef __cplusplus
extern "C" {
#endif

// Start/Stop return NULL on success, else an error string to free with TorrServerFree.
// An empty [ip] listens on every address.
char *TorrServerStart(int port, char *dataDir, char *ip);
char *TorrServerStop(void);
int TorrServerIsRunning(void);
void TorrServerFree(char *p);

#ifdef __cplusplus
}
#endif

#endif
