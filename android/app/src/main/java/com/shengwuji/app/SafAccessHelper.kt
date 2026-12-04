package com.shengwuji.app

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * SAF 目录扩展访问（2026-11-09，Markdown 导出 + 录音附件用）。
 *
 * 背景：persistent_user_dir_access_android 插件只有「选目录 + 往目录根部写
 * 文件」两个能力，而 Obsidian 库集成需要：
 * 1. 读 `.obsidian/app.json`（跟随 Obsidian 的附件目录设置 attachmentFolderPath）；
 * 2. 往子目录写文件（附件目录如 attachments/录音/，含中间目录自动创建）。
 * 本对象补齐这两个能力，经 MainActivity 的 com.shengwuji.app/app 通道
 * （safReadText / safWrite）暴露给 Dart 侧 diary_markdown_export.dart。
 *
 * 实现：DocumentsContract 树 URI 逐段解析 relativePath，每段先按 DISPLAY_NAME
 * 在子项中查找，缺了用 createDocument 建目录（DIR mime）；文件已存在时直接对
 * 旧文档 openOutputStream("wt") 截断重写（createDocument 撞名会被提供器改名成
 * 「xxx (1)」，必须走覆盖路径，自动导出重试才有幂等性）。
 *
 * 只用 Context + ContentResolver，不需要 Activity——但通道只在主 App 的
 * MainActivity 注册，悬浮窗 engine 调不到（悬浮窗写的笔记等下次开 App 补漏导出）。
 */
object SafAccessHelper {

    // ── SAF 操作一律下沉后台线程（2026-11-11 用户反馈：随手记左滑归档时
    // 切换 tab 明显卡顿一秒）──
    // MethodChannel 的 handler 跑在安卓主线程上，而这里每个调用都是
    // ContentResolver 的目录枚举 / 文件读写。归档会触发「退场移入 Obsidian
    // 归档夹」一串调用（读 md、枚举根目录、建夹、写夹、删原文件；开了录音
    // 导出还要整段读 wav 字节）——全压在主线程上时，用户紧接着点下的底部
    // tab 触摸事件要等这一串跑完才被分发，表现就是「点了没反应，一秒后才切」。
    // 单线程执行器既把 I/O 挪离主线程，又保持 Dart 侧串行 await 的先后顺序
    //（同名文件先写后删的依赖不变）。
    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "saf-access").apply { isDaemon = true }
    }
    private val mainHandler = Handler(Looper.getMainLooper())

    /**
     * 在后台线程执行 [block]，结果统一回主线程交给 [result]
     *（MethodChannel.Result 必须在平台线程回调）。异常按失败值处理，
     * 与各方法内部「吞异常返回 null/false」的既有容错口径一致。
     */
    fun <T> runAsync(result: MethodChannel.Result, block: () -> T?) {
        executor.execute {
            val value: T? = try {
                block()
            } catch (e: Exception) {
                println("⚠️ [SafAccess] 后台执行失败: ${e.message}")
                null
            }
            mainHandler.post { result.success(value) }
        }
    }

    /**
     * 读取 treeUri 下 relativePath 指向的文本文件（UTF-8）。
     * 任一段不存在 / 打不开 / 读失败返回 null，不抛异常。
     */
    fun readText(context: Context, dirUriStr: String, relativePath: String): String? {
        if (dirUriStr.isEmpty() || relativePath.isEmpty()) return null
        return try {
            val treeUri = Uri.parse(dirUriStr)
            val docUri = resolve(context, treeUri, relativePath, createMissing = false)
                ?: return null
            context.contentResolver.openInputStream(docUri)?.use {
                it.readBytes().toString(Charsets.UTF_8)
            }
        } catch (e: Exception) {
            println("⚠️ [SafAccess] 读 $relativePath 失败: ${e.message}")
            null
        }
    }

    /**
     * 把 data 写入 treeUri 下 relativePath 指向的文件（中间目录自动创建；
     * 文件已存在则截断覆盖）。成功返回 true。
     */
    fun write(
        context: Context,
        dirUriStr: String,
        relativePath: String,
        mime: String,
        data: ByteArray,
    ): Boolean {
        if (dirUriStr.isEmpty() || relativePath.isEmpty()) return false
        return try {
            val treeUri = Uri.parse(dirUriStr)
            val segments = relativePath.split('/').filter { it.isNotBlank() }
            if (segments.isEmpty()) return false

            // 逐段解析/创建目录（最后一段是文件名，单独处理）
            var parentId = DocumentsContract.getTreeDocumentId(treeUri)
            for (segment in segments.dropLast(1)) {
                parentId = findOrCreateTimeChild(
                    context, treeUri, parentId, segment,
                    DocumentsContract.Document.MIME_TYPE_DIR,
                ) ?: return false
            }

            // 文件：已存在 → 覆盖写（"wt" 截断）；不存在 → createDocument 后写
            val resolver = context.contentResolver
            val existing = findChildDocId(resolver, treeUri, parentId, segments.last())
            val fileId = existing ?: run {
                val parentUri =
                    DocumentsContract.buildDocumentUriUsingTree(treeUri, parentId)
                val created = DocumentsContract.createDocument(
                    resolver, parentUri, mime, segments.last(),
                ) ?: return false
                DocumentsContract.getDocumentId(created)
            }
            val fileUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, fileId)
            resolver.openOutputStream(fileUri, "wt")?.use { it.write(data) } ?: return false
            true
        } catch (e: Exception) {
            println("⚠️ [SafAccess] 写 $relativePath 失败: ${e.message}")
            false
        }
    }

    /** 逐段解析 relativePath（不创建），返回最终文档 URI；任一段不存在返回 null */
    private fun resolve(
        context: Context,
        treeUri: Uri,
        relativePath: String,
        createMissing: Boolean,
    ): Uri? {
        var docId = DocumentsContract.getTreeDocumentId(treeUri)
        for (segment in relativePath.split('/').filter { it.isNotBlank() }) {
            docId = if (createMissing) {
                findOrCreateTimeChild(
                    context, treeUri, docId, segment,
                    DocumentsContract.Document.MIME_TYPE_DIR,
                ) ?: return null
            } else {
                findChildDocId(context.contentResolver, treeUri, docId, segment)
                    ?: return null
            }
        }
        return DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
    }

    /** 查找 parent 下名为 name 的子文档 id；不存在返回 null */
    private fun findChildDocId(
        resolver: android.content.ContentResolver,
        treeUri: Uri,
        parentDocId: String,
        name: String,
    ): String? {
        val childrenUri =
            DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        return try {
            resolver.query(
                childrenUri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                ),
                null, null, null,
            )?.use { c ->
                while (c.moveToNext()) {
                    if (name == c.getString(1)) return c.getString(0)
                }
                null
            }
        } catch (e: Exception) {
            println("⚠️ [SafAccess] 枚举 $parentDocId 子项失败: ${e.message}")
            null
        }
    }

    /** 查找或创建子目录/文件，返回其文档 id */
    private fun findOrCreateTimeChild(
        context: Context,
        treeUri: Uri,
        parentDocId: String,
        name: String,
        mime: String,
    ): String? {
        findChildDocId(context.contentResolver, treeUri, parentDocId, name)?.let { return it }
        val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentDocId)
        val created = DocumentsContract.createDocument(
            context.contentResolver, parentUri, mime, name,
        ) ?: return null
        return DocumentsContract.getDocumentId(created)
    }

    /**
     * 删除 treeUri 下 relativePath 指向的文件（2026-11-09 删除联动 Obsidian 用）。
     * 只删文件不删目录；文件不存在视为已删（幂等），返回 true；
     * 提供器返回 false（删除被拒）或异常返回 false。
     */
    fun delete(context: Context, dirUriStr: String, relativePath: String): Boolean {
        if (dirUriStr.isEmpty() || relativePath.isEmpty()) return false
        return try {
            val treeUri = Uri.parse(dirUriStr)
            val docUri = resolve(context, treeUri, relativePath, createMissing = false)
                ?: return true // 任一段不存在 = 文件本来就不在，幂等成功
            DocumentsContract.deleteDocument(context.contentResolver, docUri)
        } catch (e: Exception) {
            println("⚠️ [SafAccess] 删 $relativePath 失败: ${e.message}")
            false
        }
    }

    /**
     * 读 treeUri 下相对路径文件的原始字节（2026-11-09 退场移入归档夹用：
     * 搬 wav 不读本地文件——删除流程会并发删本地源文件，读导出位置才是
     * 无竞态的真相源）。任一段不存在 / 打不开 / 读失败返回 null。
     */
    fun readBinary(context: Context, dirUriStr: String, relativePath: String): ByteArray? {
        if (dirUriStr.isEmpty() || relativePath.isEmpty()) return null
        return try {
            val treeUri = Uri.parse(dirUriStr)
            val docUri = resolve(context, treeUri, relativePath, createMissing = false)
                ?: return null
            context.contentResolver.openInputStream(docUri)?.use { it.readBytes() }
        } catch (e: Exception) {
            println("⚠️ [SafAccess] 读二进制 $relativePath 失败: ${e.message}")
            null
        }
    }
}
