#include <sys/types.h>
int qo_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
             int input, int output, int error, pid_t *pid);
