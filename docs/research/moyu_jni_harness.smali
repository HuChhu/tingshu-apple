.class public Lcom/moyu/harness/Main;
.super Ljava/lang/Object;
.source "Main.java"
.method static constructor <clinit>()V
    .registers 2
    const-string v0, "/data/local/tmp/libmoyu_harness.so"
    invoke-static {v0}, Ljava/lang/System;->load(Ljava/lang/String;)V
    return-void
.end method
.method public constructor <init>()V
    .registers 1
    invoke-direct {p0}, Ljava/lang/Object;-><init>()V
    return-void
.end method
.method public static native process(Ljava/lang/String;Ljava/lang/String;)I
.end method
.method public static main([Ljava/lang/String;)V
    .registers 2
    const-string v0, "/data/local/tmp/moyu-test-input.txt"
    const-string v1, "/data/local/tmp/moyu-out"
    invoke-static {v0, v1}, Lcom/moyu/harness/Main;->process(Ljava/lang/String;Ljava/lang/String;)I
    move-result v0
    sget-object v1, Ljava/lang/System;->out:Ljava/io/PrintStream;
    invoke-virtual {v1, v0}, Ljava/io/PrintStream;->println(I)V
    return-void
.end method.end method.end method
