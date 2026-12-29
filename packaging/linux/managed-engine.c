#define _GNU_SOURCE
#include <sys/prctl.h>
#include <sys/wait.h>
#include <signal.h>
#include <unistd.h>
#include <stdio.h>
#include <errno.h>
#include <stdlib.h>

/* Keep a guardian in the owned process group. An exec-only PDEATHSIG wrapper
 * kills the main engine on application death but can leave its helpers alive.
 * This handler is retained by the guardian and kills the entire owned group.
 * kill/_exit are async-signal-safe; no library cleanup runs in the handler. */
static void application_gone(int signal_number) {
    (void)signal_number;
    kill(0, SIGKILL);
    _exit(1);
}
int main(int argc, char **argv) {
    if (argc < 2 || argv[1][0] != '/') return 2;
    pid_t parent = getppid();
    if (parent == 1 || setpgid(0, 0) == -1) return 1;
    struct sigaction action = {0};
    action.sa_handler = application_gone;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGUSR1, &action, NULL) == -1) return 1;
    sigset_t unblock;
    sigemptyset(&unblock);
    sigaddset(&unblock, SIGUSR1);
    if (sigprocmask(SIG_UNBLOCK, &unblock, NULL) == -1) return 1;
    struct sigaction child_status = {0};
    child_status.sa_handler = SIG_DFL;
    sigemptyset(&child_status.sa_mask);
    if (sigaction(SIGCHLD, &child_status, NULL) == -1 ||
        prctl(PR_SET_PDEATHSIG, SIGUSR1) == -1) return 1;
    if (getppid() != parent) application_gone(0);
    pid_t guardian = getpid();
    pid_t child = fork();
    if (child == -1) return 1;
    if (child == 0) {
        /* Also terminate if the guardian is killed before group cleanup. */
        if (prctl(PR_SET_PDEATHSIG, SIGKILL) == -1 || getppid() != guardian) _exit(1);
        action.sa_handler = SIG_DFL;
        if (sigaction(SIGUSR1, &action, NULL) == -1) _exit(1);
        execv(argv[1], argv + 1);
        perror("ZASKIA managed engine");
        _exit(127);
    }
    int status;
    while (waitpid(child, &status, 0) == -1) {
        if (errno != EINTR) return 1;
    }
    /* The native owner keeps this PID unreaped and cleans its group. Preserve
     * the engine's actual status instead of making failures appear successful. */
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) {
        int signal_number = WTERMSIG(status);
        action.sa_handler = SIG_DFL;
        sigaction(signal_number, &action, NULL);
        kill(getpid(), signal_number);
        _exit(128 + signal_number);
    }
    return 1;
}
