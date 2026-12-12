package com.local.audiobook.core.net

import io.ktor.client.*
import io.ktor.client.request.*
import io.ktor.client.statement.*
import io.ktor.http.*

// JVM 形态：Ktor CIO。commonMain 引擎 + 引擎注入 = actual 触点 0（契约 C3）
class KtorJsonFetcher(private val client: HttpClient) : JsonFetcher {

    /** 响应头一律小写键：站点/引擎对大小写没有统一约定，统一在这里归一 */
    private fun headersOf(resp: HttpResponse): Map<String, String> =
        resp.headers.entries().associate { it.key.lowercase() to it.value.joinToString(", ") }

    private fun lengthOf(resp: HttpResponse): Long =
        resp.headers[HttpHeaders.ContentLength]?.toLongOrNull() ?: -1L

    override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome = try {
        val resp = client.get(url) { headers.forEach { (k, v) -> header(k, v) } }
        if (resp.status.value in 200..299) {
            FetchOutcome.Ok(resp.status.value, resp.bodyAsText(), headersOf(resp), lengthOf(resp))
        } else {
            FetchOutcome.Failed("HTTP", "status=" + resp.status.value + " url=" + url.take(80))
        }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Exception) {
        FetchOutcome.Failed(e.javaClass.simpleName, e.message ?: "")
    }

    override suspend fun post(url: String, headers: Map<String, String>, form: Map<String, String>): FetchOutcome = try {
        val body = form.entries.joinToString("&") { (k, v) ->
            java.net.URLEncoder.encode(k, "UTF-8") + "=" + java.net.URLEncoder.encode(v, "UTF-8")
        }
        val resp = client.post(url) {
            headers.forEach { (k, v) -> header(k, v) }
            contentType(ContentType.Application.FormUrlEncoded)
            setBody(body)
        }
        FetchOutcome.Ok(resp.status.value, resp.bodyAsText(), headersOf(resp), lengthOf(resp))
    } catch (e: kotlinx.coroutines.CancellationException) {
        // 【2026-12-01】原来只有 catch (Exception)，取消会被转成 Failed 返回 ——
        // 模板站的 POST 取址取消后继续占着限速位。与 get 同款：取消必须透传。
        throw e
    } catch (e: Exception) {
        FetchOutcome.Failed(e.javaClass.simpleName, e.message ?: "")
    }

    override suspend fun postJson(url: String, headers: Map<String, String>, jsonBody: String): FetchOutcome = try {
        val resp = client.post(url) {
            headers.forEach { (k, v) -> header(k, v) }
            contentType(ContentType.Application.Json)
            setBody(jsonBody)
        }
        if (resp.status.value in 200..299) {
            FetchOutcome.Ok(resp.status.value, resp.bodyAsText(), headersOf(resp), lengthOf(resp))
        } else {
            FetchOutcome.Failed("HTTP", "status=" + resp.status.value + " url=" + url.take(80))
        }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Exception) {
        FetchOutcome.Failed(e.javaClass.simpleName, e.message ?: "")
    }

    override suspend fun head(url: String, headers: Map<String, String>): FetchOutcome? = try {
        val resp = client.head(url) { headers.forEach { (k, v) -> header(k, v) } }
        if (resp.status.value in 200..299) {
            FetchOutcome.Ok(resp.status.value, "", headersOf(resp), lengthOf(resp))
        } else {
            FetchOutcome.Failed("HTTP", "status=" + resp.status.value + " url=" + url.take(80))
        }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Exception) {
        null   // 量不到就是量不到，不能因为 HEAD 失败影响播放
    }
}
