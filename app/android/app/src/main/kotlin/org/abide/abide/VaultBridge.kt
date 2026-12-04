package org.abide.abide

import android.content.Context
import android.net.Uri
import androidx.documentfile.provider.DocumentFile

/**
 * Files in the Obsidian vault folder the person picked (Storage Access
 * Framework). Paths are vault-relative with "/" separators. Every method is
 * blocking: call off the main thread.
 */
class VaultBridge(private val context: Context, treeUri: String) {
    private val root: DocumentFile = DocumentFile.fromTreeUri(context, Uri.parse(treeUri))
        ?: throw IllegalStateException("vault folder not available")

    val name: String get() = root.name ?: "Vault"

    val isVault: Boolean get() = root.findFile(".obsidian")?.isDirectory == true

    private fun segments(path: String) = path.split('/').filter { it.isNotEmpty() && it != "." && it != ".." }

    private fun find(path: String): DocumentFile? {
        var cur: DocumentFile = root
        for (seg in segments(path)) cur = cur.findFile(seg) ?: return null
        return cur
    }

    fun read(path: String): String? {
        val f = find(path)?.takeIf { it.isFile } ?: return null
        return context.contentResolver.openInputStream(f.uri)?.use { it.readBytes().toString(Charsets.UTF_8) }
    }

    /** Creates folders and the file as needed, replacing its contents. */
    fun write(path: String, content: String): Boolean {
        val segs = segments(path)
        if (segs.isEmpty()) return false
        var dir: DocumentFile = root
        for (seg in segs.dropLast(1)) {
            dir = dir.findFile(seg)?.takeIf { it.isDirectory } ?: dir.createDirectory(seg) ?: return false
        }
        val name = segs.last()
        val file = dir.findFile(name)?.takeIf { it.isFile }
            // application/octet-stream keeps the exact name (no ".md" added twice).
            ?: dir.createFile("application/octet-stream", name) ?: return false
        context.contentResolver.openOutputStream(file.uri, "wt")?.use {
            it.write(content.toByteArray(Charsets.UTF_8))
        } ?: return false
        return true
    }

    /** File names (not folders) directly inside [dir], or null if it doesn't exist. */
    fun list(dir: String): List<String>? {
        val d = if (segments(dir).isEmpty()) root else find(dir)?.takeIf { it.isDirectory } ?: return null
        return d.listFiles().filter { it.isFile }.mapNotNull { it.name }
    }
}
