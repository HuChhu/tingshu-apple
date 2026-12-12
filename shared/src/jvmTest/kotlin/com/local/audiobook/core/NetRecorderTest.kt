package com.local.audiobook.core

import com.local.audiobook.core.net.NetRecorder
import com.local.audiobook.core.net.installNetRecorder
import com.sun.net.httpserver.HttpServer
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsBytes
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import java.net.InetSocketAddress
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * 引擎请求记录器（NetRecorder）的行为测试。
 *
 * 单测跑在 JVM 上，但被测代码是 commonMain 的同一份 —— 覆盖三件最容易出事的事：
 *  1. 环形缓冲满了确实丢最旧的、且 drain 一次就清空（否则日志页每开一次都重复一批）；
 *  2. 观察器装上去以后业务响应**完整**（Ktor 的 ResponseObserver 会把正文 split 一份给观察者，
 *     代码里必须把它读干净，否则业务侧读到缓冲满就会卡住 —— 用 64KB 正文专门验这条）；
 *  3. 超大正文只记元信息（body=skipped），一行都不多读。
 *
 * 注意：ResponseObserver 的回调是**异步**的（响应交回业务之后才跑），所以断言前要等它落地，
 * 不能 get() 完立刻 drain —— 这也是真机上「刚请求完就打开日志页可能差最后一条」的原因。
 */
class NetRecorderTest {

    private val payloadSmall = ByteArray(64 * 1024) { 0x61 }
    private val payloadBig = ByteArray(300 * 1024) { 0x62 }

    private fun serveOnce(path: String, payload: ByteArray): Pair<HttpServer, Int> {
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext(path) { ex ->
            ex.sendResponseHeaders(200, payload.size.toLong())
            ex.responseBody.use { it.write(payload) }
        }
        server.start()
        return server to server.address.port
    }

    /** 等异步回调落地最多 3 秒；超时返回已拿到的东西，交给断言报错 */
    private suspend fun awaitDrain(timeoutMs: Long = 3_000): String {
        var waited = 0L
        while (waited < timeoutMs) {
            val got = NetRecorder.drain()
            if (got.isNotEmpty()) return got
            delay(20)
            waited += 20
        }
        return NetRecorder.drain()
    }

    @Test
    fun ringBufferKeepsNewestAndDrainsOnce() {
        NetRecorder.drain()                                   // 单例是全局的，先清场
        repeat(300) { NetRecorder.record("line-" + it) }
        val out = NetRecorder.drain().lines().filter { it.isNotEmpty() }
        // 256 条缓冲 + 1 条 dropped 汇总
        assertEquals(257, out.size, "容量应为 256 条 + 1 行丢弃汇总")
        assertEquals("line-44", out.first(), "满了应丢最旧的 44 条")
        assertEquals("line-299", out[255], "最后一条应是最新的")
        assertTrue(out.last().startsWith("dropped=44"), "应如实报告丢弃条数: " + out.last())
        assertEquals("", NetRecorder.drain(), "drain 之后必须清空，重复打开日志页不能拿到重复内容")
    }

    @Test
    fun pluginRecordsSmallResponseAndKeepsBodyIntact() = runBlocking {
        val (server, port) = serveOnce("/api/album", payloadSmall)
        try {
            val client = HttpClient(CIO) { installNetRecorder() }
            try {
                NetRecorder.drain()
                val resp = client.get("http://127.0.0.1:" + port + "/api/album?id=1")
                val bytes = resp.bodyAsBytes()
                // 观察器不能吃掉业务响应
                assertEquals(payloadSmall.size, bytes.size, "业务侧拿到的正文被观察器截断了")
                val line = awaitDrain()
                assertTrue(line.contains("status=200"), "应记录状态码: " + line)
                assertTrue(line.contains("/api/album"), "应记录路径: " + line)
                assertTrue(line.contains("len=" + payloadSmall.size), "应记录正文长度: " + line)
                assertTrue(!line.contains("id=1"), "不能把 query 写进日志（里面常有 token）: " + line)
            } finally {
                client.close()
            }
        } finally {
            server.stop(0)
        }
    }

    @Test
    fun bigBodyIsSkippedAndStillArrives() = runBlocking {
        val (server, port) = serveOnce("/api/detail", payloadBig)
        try {
            val client = HttpClient(CIO) { installNetRecorder() }
            try {
                NetRecorder.drain()
                val resp = client.get("http://127.0.0.1:" + port + "/api/detail")
                val bytes = resp.bodyAsBytes()
                assertEquals(payloadBig.size, bytes.size, "超大正文也必须原样到达业务侧")
                val line = awaitDrain()
                assertTrue(line.contains("body=skipped"), "超过 256KB 应只记元信息: " + line)
                assertTrue(line.contains("status=200"), "跳过的也要记状态码: " + line)
            } finally {
                client.close()
            }
        } finally {
            server.stop(0)
        }
    }
}
