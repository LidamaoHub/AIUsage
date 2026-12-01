#include "ProcessSupport.h"
#include <spawn.h>
#include <unistd.h>

int qo_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
             int input, int output, int error, pid_t *pid) {
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attr;
    posix_spawn_file_actions_init(&actions);
    posix_spawnattr_init(&attr);
    int result = posix_spawn_file_actions_addchdir_np(&actions, cwd);
    if (!result) result = posix_spawn_file_actions_adddup2(&actions, input, STDIN_FILENO);
    if (!result) result = posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO);
    if (!result) result = posix_spawn_file_actions_adddup2(&actions, error, STDERR_FILENO);
    // CLOEXEC_DEFAULT prevents unrelated app descriptors leaking to official CLIs.
    if (!result) result = posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT);
    if (!result) result = posix_spawnattr_setpgroup(&attr, 0);
    if (!result) result = posix_spawn(pid, path, &actions, &attr, argv, envp);
    posix_spawnattr_destroy(&attr);
    posix_spawn_file_actions_destroy(&actions);
    return result;
}
