/* Original lifecycle wrapper: the Rust host retains a pipe to our stdin.
 * EOF means the host died. Reap the engine before exiting; no shell involved. */
#include <errno.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
static volatile sig_atomic_t interrupted;
static void stop(int sig) { interrupted = sig; }
int main(int argc, char **argv) {
    char self[PATH_MAX]; uint32_t size=sizeof(self);
    if (_NSGetExecutablePath(self,&size)!=0) return 126;
    char *slash=strrchr(self,'/'); if(!slash) return 126;
    if ((size_t)(slash+1-self)+sizeof("llama-server")>sizeof(self))return 126;
    strcpy(slash+1,"llama-server");
    struct sigaction action={0}; action.sa_handler=stop;
    sigaction(SIGTERM,&action,NULL);sigaction(SIGINT,&action,NULL);
    pid_t child=fork();if(child<0)return 126;
    if(child==0){
        int input=open("/dev/null",O_RDONLY);if(input<0)_exit(126);
        if(dup2(input,STDIN_FILENO)<0)_exit(126);close(input);
        argv[0]=self;execv(self,argv);_exit(127);
    }
    (void)argc;
    int status=0;
    for(;;){
        pid_t result=waitpid(child,&status,WNOHANG);
        if(result==child) return WIFEXITED(status)?WEXITSTATUS(status):128+WTERMSIG(status);
        if(result<0&&errno!=EINTR)return 126;
        struct pollfd pipe={STDIN_FILENO,POLLIN|POLLHUP,0};
        int polled=poll(&pipe,1,100);
        if(interrupted || (polled>0&&(pipe.revents&(POLLHUP|POLLERR|POLLNVAL))))break;
        if(polled>0&&(pipe.revents&POLLIN)){char byte;if(read(STDIN_FILENO,&byte,1)<=0)break;}
        if(polled<0&&errno!=EINTR)break;
    }
    kill(child,SIGTERM);
    for(int n=0;n<30;n++){
        if(waitpid(child,&status,WNOHANG)==child)return 0;
        usleep(100000);
    }
    kill(child,SIGKILL);while(waitpid(child,&status,0)<0&&errno==EINTR){}
    return 0;
}
