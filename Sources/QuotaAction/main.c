// A terminal-only helper. Never handles or persists CLI output or credentials.
#include <spawn.h>
#include <sys/wait.h>
#include <sys/stat.h>
#include <unistd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <limits.h>
extern char **environ;
static volatile sig_atomic_t interrupted = 0;
static void interrupt_action(int value) { interrupted = value; }
int main(int argc, char **argv) {
    if (argc < 3 || !isatty(STDIN_FILENO)) return 64;
    const char *directory = argv[1];
    char cancel[PATH_MAX], result[PATH_MAX], work[PATH_MAX];
    snprintf(cancel, sizeof(cancel), "%s/cancel", directory);
    snprintf(result, sizeof(result), "%s/result", directory);
    snprintf(work, sizeof(work), "%s/work", directory);
    if (chdir(work)) return 65;
    signal(SIGHUP, interrupt_action);
    signal(SIGTERM, interrupt_action);
    signal(SIGINT, interrupt_action);
    signal(SIGTTOU, SIG_IGN);
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    sigset_t defaults;
    sigemptyset(&defaults);
    sigaddset(&defaults, SIGINT); sigaddset(&defaults, SIGTERM);
    sigaddset(&defaults, SIGHUP); sigaddset(&defaults, SIGTTOU);
    posix_spawnattr_setsigdefault(&attr, &defaults);
    posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF);
    posix_spawnattr_setpgroup(&attr, 0);
    pid_t child;
    int was_cancelled = access(cancel, F_OK) == 0;
    int launched = was_cancelled ? 1 : posix_spawn(&child, argv[2], NULL, &attr, &argv[2], environ);
    posix_spawnattr_destroy(&attr);
    int code = was_cancelled ? 130 : 127, status = 0;
    if (!launched) {
        tcsetpgrp(STDIN_FILENO, child);
        kill(-child, SIGCONT);
        time_t start = time(NULL);
        for (;;) {
            pid_t done = waitpid(child, &status, WNOHANG);
            if (done == child) { code = WIFEXITED(status) ? WEXITSTATUS(status) : 130; break; }
            if (done < 0) { code = 130; break; }
            if (interrupted || access(cancel, F_OK) == 0 || time(NULL) - start > 900) {
                kill(-child, SIGTERM);
                usleep(250000);
                kill(-child, SIGKILL);
                waitpid(child, &status, 0);
                code = 130; break;
            }
            usleep(100000);
        }
        kill(-child, SIGKILL); // Clean up this action's descendants, including after normal exit.
        tcsetpgrp(STDIN_FILENO, getpgrp());
    }
    char temporary[PATH_MAX];
    snprintf(temporary, sizeof(temporary), "%s/result.tmp", directory);
    FILE *file = fopen(temporary, "w");
    if (file) { fprintf(file, "%d", code); fclose(file); rename(temporary, result); }
    printf("\n额度观察：%s。请返回 App 继续；可关闭此终端窗口。\n", code == 0 ? "操作已完成" : "操作已取消或未完成");
    return code;
}
