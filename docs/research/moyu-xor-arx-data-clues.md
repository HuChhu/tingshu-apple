# 摸鱼 0x43480 / XOR-ARX 数据侧核对（task-60）

> 协助 task-60；只写 docs/research/，不生成 moyu-xor-arx-final.md 主报告。
> 输入：/tmp/moyu/lib/arm64-v8a/libmediacore.so、/tmp/libmediacore.dis、/tmp/moyu-xor.txt、docs/research/moyu-ptrace-plain-samples.txt、docs/research/moyu-keystream-final.md。
> 时间：2026-11-29 23:48–00:20（Asia/Shanghai）。

## 一、结论先行

0x43480 不是响应解密/KEY SCHEDULE 函数，而是错误消息构造路径。

静态跟踪 + Unicorn 模拟结果：
- PC=0x43480 入口在 flag=0 时执行 21,204 条 AArch64 指令；
- 0x503ec0 输出 32 字节 UTF-8：A 层加密被拒绝：明文为；
- 0x503e90 的 32 字节“静态表”只是这段错误消息的编码源，不是 AES/ChaCha key；
- 因此 task-59 中“0x43480 是自定义 XOR-ARX key schedule”的判断应纠正；它不能用于生成 147 条响应 keystream。

真正的响应输出路径仍是 0x5a0bc JNI 入口 → 0x14372c 输出 std::string；0x720f0 也是该路径上的辅助函数，但 0x43480 不在响应解密主链上。后续应从 0x5a0bc / 0x720f0 / 0x14372c 的实际数据流取 key/state，而不是 0x43480。

## 二、0x43480 静态结构

入口：/tmp/libmediacore.dis 行 20149（0x43480）。

开头：
- 0x434b4：读取全局 0x505ab0（ldar），判断是否已初始化；
- 0x434d0：cmp w8,#0；cset eq；
- 0x434fc：tbnz w8,#0 → 0x43504；否则 b 0x57fd0（错误/初始化分支）；
- 0x43514 起读取 0x503e90 的 32 字节；
- 逐字节执行大量 ldrb / eor / and / orr / strb，写入 0x503ec0；
- 0x503ec0 是输出缓冲区，不是加密状态。

静态表原始字节（.data 0x503e90，文件偏移 0x4fbe90）：
264554244da9eeb4b720318d20b61bbb4b1ef751045c115c727d65322e6a3db4
（32 字节）

0x503ec0 运行后首 32 字节：
4120e5b182e58aa0e5af86e8a2abe68b92e7bb9defbc9ae6988ee69687e4b8ba

解码：
A 层加密被拒绝：明文为

这不是密钥、nonce、AES S-box 或 ChaCha 常量；是错误提示字符串。

## 三、Unicorn 模拟证据

使用 Unicorn 2.1.4 / ARM64：
- 将 libmediacore 的三个 PT_LOAD 段按 vaddr 映射：
  - 0x0, filesz 0x4f87e0
  - 0x4fc7e0, filesz 0x3640, memsz 0x3820
  - 0x503e20, filesz 0x1c48, memsz 0x2a68
- 栈 0x70000000；设置 0x505ab0=0；
- 从 0x43480 开始执行，停止于 0x57fd0；
- 指令数 21,204；
- 读取 0x503ec0 得到上述 UTF-8 错误消息。

可执行脚本：docs/research/moyu_emulate_43480.py。

