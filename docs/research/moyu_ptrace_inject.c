#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdint.h>
#include <signal.h>
#include <sys/ptrace.h>
#include <sys/wait.h>
#include <sys/uio.h>
#include <asm/ptrace.h>
#include <elf.h>

static int getregs(int tid, struct user_pt_regs* r){struct iovec iov={r,sizeof(*r)};return ptrace(PTRACE_GETREGSET,tid,(void*)NT_PRSTATUS,&iov);}
static int setregs(int tid, struct user_pt_regs* r){struct iovec iov={r,sizeof(*r)};return ptrace(PTRACE_SETREGSET,tid,(void*)NT_PRSTATUS,&iov);}
static int memwrite(int pid, unsigned long a, const void* b, size_t n){struct iovec l={(void*)b,n},r={(void*)a,n};ssize_t x=process_vm_writev(pid,&l,1,&r,1,0);if(x==(ssize_t)n)return 0;return -1;}
static unsigned long find_map(int pid,const char* needle){char p[64];snprintf(p,sizeof(p),"/proc/%d/maps",pid);FILE*f=fopen(p,"r");if(!f)return 0;char line[512];unsigned long base=0;while(fgets(line,sizeof(line),f)){unsigned long a,b;char perms[8],path[256];path[0]=0;if(sscanf(line,"%lx-%lx %7s %*s %*s %*s %255[^\n]",&a,&b,perms,path)>=3){if(strstr(path,needle)){base=a;break;}}}fclose(f);return base;}
int main(int argc,char**argv){if(argc<3){fprintf(stderr,"usage pid libpath [tid]\n");return 2;}int pid=atoi(argv[1]);const char*lib=argv[2];int tid=(argc>3)?atoi(argv[3]):pid;
 unsigned long dlbase=find_map(pid,"libdl.so"); if(!dlbase){fprintf(stderr,"no libdl\n");return 3;} unsigned long dlopen=dlbase+0x101c;
 if(ptrace(PTRACE_ATTACH,tid,0,0)<0){perror("attach");return 5;}int st;waitpid(tid,&st,__WALL);
 struct user_pt_regs orig,regs; memset(&orig,0,sizeof(orig)); if(getregs(tid,&orig)<0){perror("getregs");return 6;} regs=orig;
 unsigned long pathaddr=regs.sp-0x800; if(memwrite(pid,pathaddr,lib,strlen(lib)+1)<0){fprintf(stderr,"write path fail\n");return 7;}
 regs.regs[0]=pathaddr; regs.regs[1]=2; regs.pc=dlopen; regs.regs[30]=orig.pc;
 if(setregs(tid,&regs)<0){perror("setregs");return 8;}
 ptrace(PTRACE_DETACH,tid,0,0);
 fprintf(stderr,"dlopen_queued");
 return 0;}
