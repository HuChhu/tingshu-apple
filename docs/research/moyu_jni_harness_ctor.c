#define _GNU_SOURCE
#include <jni.h>
#include <dlfcn.h>
#include <link.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>

typedef jstring (*DecryptFn)(JNIEnv*, jobject, jstring);
typedef jint (*GetVMsFn)(JavaVM**, jsize, jsize*);
static DecryptFn g_decrypt;
static int find_lib(struct dl_phdr_info* info,size_t size,void* data){if(info->dlpi_name&&strstr(info->dlpi_name,"libmediacore.so")){*(unsigned long*)data=(unsigned long)info->dlpi_addr;return 1;}return 0;}
static void logmsg(const char* s){FILE*f=fopen("/data/data/com.crawler.listener/files/harness.log","a");if(f){fputs(s,f);fputc(10,f);fclose(f);}}
__attribute__((constructor)) static void run(void){
  logmsg("ctor_start");
  void* sym=dlsym(RTLD_DEFAULT,"JNI_GetCreatedJavaVMs");
  if(!sym){logmsg("no JNI_GetCreatedJavaVMs");return;}
  JavaVM* vm=NULL; jsize n=0; jint r=((GetVMsFn)sym)(&vm,1,&n);
  if(r!=0||!vm){logmsg("no vm");return;}
  JNIEnv* env=NULL; if((*vm)->AttachCurrentThread(vm,(void**)&env,NULL)!=0||!env){logmsg("attach fail");return;}
  unsigned long base=0; dl_iterate_phdr(find_lib,&base);
  if(!base){logmsg("no lib base");return;}
  g_decrypt=(DecryptFn)(base+0x5a0bc);
  const char* in="/data/data/com.crawler.listener/files/moyu-test-input.txt";
  const char* out="/data/data/com.crawler.listener/files/moyu-harness-out";
  mkdir(out,0777);
  FILE* fi=fopen(in,"r"); if(!fi){logmsg("open input fail");return;}
  char line[65536]; int idx=0;
  while(fgets(line,sizeof(line),fi)){size_t len=strlen(line);while(len&&(line[len-1]=='\n'||line[len-1]=='\r'))line[--len]=0;if(!len)continue;
    jstring js=(*env)->NewStringUTF(env,line); if(!js){logmsg("newstring fail");break;}
    jstring ret=g_decrypt(env,NULL,js);
    char path[512]; snprintf(path,sizeof(path),"%s/%04d.json",out,idx); FILE* fo=fopen(path,"wb");
    if(fo){if(ret){const char* rs=(*env)->GetStringUTFChars(env,ret,NULL);if(rs){fwrite(rs,1,strlen(rs),fo);(*env)->ReleaseStringUTFChars(env,ret,rs);}}fclose(fo);}
    if(ret)(*env)->DeleteLocalRef(env,ret); (*env)->DeleteLocalRef(env,js); idx++;
  }
  fclose(fi); logmsg("ctor_done");
}
