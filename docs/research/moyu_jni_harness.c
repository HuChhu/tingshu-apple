#define _GNU_SOURCE
#include <jni.h>
#include <dlfcn.h>
#include <link.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

typedef jstring (*DecryptFn)(JNIEnv*, jobject, jstring);
static DecryptFn g_decrypt=NULL; static void* g_lib=NULL; static JavaVM* g_vm=NULL;
static int find_lib(struct dl_phdr_info* info,size_t size,void* data){if(info->dlpi_name&&strstr(info->dlpi_name,"libmediacore.so")){*(unsigned long*)data=(unsigned long)info->dlpi_addr;return 1;}return 0;}
static int ensure_loaded(JNIEnv* env){if(g_decrypt)return 0;g_lib=dlopen("/data/app/~~IKFEADc5OfqCu-E8-Mvhdg==/com.crawler.listener-XWrpixSfzvXxJzh8ix3fvQ==/lib/arm64/libmediacore.so",RTLD_NOW|RTLD_GLOBAL);if(!g_lib)return -1; void* onload=dlsym(g_lib,"JNI_OnLoad"); if(onload && g_vm){ ((jint(*)(JavaVM*,void*))onload)(g_vm,NULL); }unsigned long base=0;dl_iterate_phdr(find_lib,&base);if(!base)return -2;g_decrypt=(DecryptFn)(base+0x5a0bc);return 0;}
JNIEXPORT jint JNI_OnLoad(JavaVM* vm,void* r){g_vm=vm; return JNI_VERSION_1_6;}
JNIEXPORT jint JNICALL Java_com_moyu_harness_Main_process(JNIEnv* env,jclass cls,jstring input,jstring output){
 if(ensure_loaded(env)!=0){fprintf(stderr,"load_failed lib=%p errno=%d\n",g_lib);return -1;}
 const char* in=(*env)->GetStringUTFChars(env,input,NULL); const char* out=(*env)->GetStringUTFChars(env,output,NULL);
 mkdir(out,0777); FILE* fi=fopen(in,"r"); if(!fi){fprintf(stderr,"open failed %s\n",in);return -3;}
 char line[65536]; int idx=0;
 while(fgets(line,sizeof(line),fi)){size_t n=strlen(line);while(n&&(line[n-1]=='\n'||line[n-1]=='\r'))line[--n]=0;if(!n)continue;
  jstring js=(*env)->NewStringUTF(env,line); if(!js){fprintf(stderr,"NewStringUTF fail %d\n",idx);break;}
  jstring ret=g_decrypt(env,cls,js);
  char path[1024]; snprintf(path,sizeof(path),"%s/%04d.json",out,idx); FILE* fo=fopen(path,"wb");
  if(fo){if(ret){const char* rs=(*env)->GetStringUTFChars(env,ret,NULL);if(rs){fwrite(rs,1,strlen(rs),fo);(*env)->ReleaseStringUTFChars(env,ret,rs);}}fclose(fo);}
  if(ret)(*env)->DeleteLocalRef(env,ret); (*env)->DeleteLocalRef(env,js); idx++;
 }
 fclose(fi); (*env)->ReleaseStringUTFChars(env,input,in); (*env)->ReleaseStringUTFChars(env,output,out); return idx;
}
