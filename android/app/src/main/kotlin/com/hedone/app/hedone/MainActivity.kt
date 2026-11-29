package com.hedone.app.hedone

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
  companion object {
    private const val CHANNEL_NAME = "hedone/image_picker"
    private const val THEME_CHANNEL_NAME = "hedone/system_theme"
    private const val APP_LOCK_CHANNEL_NAME = "hedone/app_lock"
    private const val MEDIA_SAVER_CHANNEL_NAME = "hedone/media_saver"
    private const val VOLUME_KEYS_CHANNEL_NAME = "hedone/volume_keys"
    private const val PICK_IMAGE_REQUEST_CODE = 7101
  }

  private var pendingResult: MethodChannel.Result? = null
  private var volumeKeyChannel: MethodChannel? = null
  private var interceptVolumeKeys: Boolean = false

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val messenger = flutterEngine.dartExecutor.binaryMessenger

    MethodChannel(messenger, CHANNEL_NAME)
      .setMethodCallHandler { call, result ->
        if (call.method == "pickImage") {
          if (pendingResult != null) {
            result.error("ALREADY_ACTIVE", "图片选择窗口已打开", null)
            return@setMethodCallHandler
          }
          pendingResult = result
          val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
          }
          try {
            startActivityForResult(intent, PICK_IMAGE_REQUEST_CODE)
          } catch (e: Exception) {
            pendingResult = null
            result.error("LAUNCH_FAILED", e.message, null)
          }
        } else {
          result.notImplemented()
        }
      }

    MethodChannel(messenger, THEME_CHANNEL_NAME)
      .setMethodCallHandler { call, result ->
        if (call.method == "getSystemAccentColor") {
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val colorInt = resources.getColor(android.R.color.system_accent1_500, theme)
            result.success(
              mapOf(
                "supported" to true,
                "seedColor" to (colorInt.toLong() and 0xFFFFFFFFL)
              )
            )
          } else {
            result.success(mapOf("supported" to false, "seedColor" to null))
          }
        } else {
          result.notImplemented()
        }
      }

    MethodChannel(messenger, APP_LOCK_CHANNEL_NAME)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "canAuthenticate" -> result.success(canAuthenticateBiometrics())
          "authenticate" -> {
            val title = call.argument<String>("title") ?: "解锁 Hedone"
            val subtitle = call.argument<String>("subtitle") ?: "请验证指纹或系统生物识别以继续"
            val cancelText = call.argument<String>("cancelText") ?: "使用密码"
            authenticateWithBiometrics(title, subtitle, cancelText, result)
          }
          else -> result.notImplemented()
        }
      }

    MethodChannel(messenger, MEDIA_SAVER_CHANNEL_NAME)
      .setMethodCallHandler { call, result ->
        if (call.method == "saveImageToGallery") {
          val bytes = call.argument<ByteArray>("bytes")
          val fileName = call.argument<String>("fileName") ?: "hedone_${System.currentTimeMillis()}.jpg"
          val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
          if (bytes == null || bytes.isEmpty()) {
            result.success(
              mapOf(
                "success" to false,
                "errorMessage" to "图片内容为空"
              )
            )
            return@setMethodCallHandler
          }
          saveImageToGallery(bytes, fileName, mimeType, result)
        } else {
          result.notImplemented()
        }
      }

    volumeKeyChannel = MethodChannel(messenger, VOLUME_KEYS_CHANNEL_NAME).apply {
      setMethodCallHandler { call, result ->
        if (call.method == "setInterceptEnabled") {
          interceptVolumeKeys = call.arguments as? Boolean ?: false
          result.success(null)
        } else {
          result.notImplemented()
        }
      }
    }
  }

  override fun dispatchKeyEvent(event: KeyEvent): Boolean {
    if (interceptVolumeKeys &&
      (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
        event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
    ) {
      if (event.action == KeyEvent.ACTION_DOWN) {
        val dir = if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP) "up" else "down"
        volumeKeyChannel?.invokeMethod("onVolumeKey", dir)
      }
      return true
    }
    return super.dispatchKeyEvent(event)
  }

  private fun saveImageToGallery(
    bytes: ByteArray,
    fileName: String,
    mimeType: String,
    result: MethodChannel.Result
  ) {
    Thread {
      try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
          val relativePath = "${Environment.DIRECTORY_PICTURES}/Hedone"
          val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
            put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
            put(MediaStore.Images.Media.IS_PENDING, 1)
          }
          val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("无法创建相册媒体记录")
          try {
            contentResolver.openOutputStream(uri)?.use { out ->
              out.write(bytes)
              out.flush()
            } ?: throw IllegalStateException("无法写入相册文件")
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
          } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
          }
          runOnUiThread {
            result.success(
              mapOf(
                "success" to true,
                "savedPath" to uri.toString(),
                "displayLocation" to "$relativePath/$fileName"
              )
            )
          }
        } else {
          @Suppress("DEPRECATION")
          val picturesDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
          val outDir = File(picturesDir, "Hedone")
          if (!outDir.exists()) outDir.mkdirs()
          val outFile = File(outDir, fileName)
          FileOutputStream(outFile).use { out ->
            out.write(bytes)
            out.flush()
          }
          MediaScannerConnection.scanFile(
            this,
            arrayOf(outFile.absolutePath),
            arrayOf(mimeType),
            null
          )
          runOnUiThread {
            result.success(
              mapOf(
                "success" to true,
                "savedPath" to outFile.absolutePath,
                "displayLocation" to outFile.absolutePath
              )
            )
          }
        }
      } catch (e: Exception) {
        runOnUiThread {
          result.success(
            mapOf(
              "success" to false,
              "errorMessage" to (e.message ?: "保存失败")
            )
          )
        }
      }
    }.start()
  }

  private fun canAuthenticateBiometrics(): Boolean {
    return when {
      Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> {
        val manager = getSystemService(BiometricManager::class.java)
        manager?.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK) ==
          BiometricManager.BIOMETRIC_SUCCESS
      }
      Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> {
        val manager = getSystemService(BiometricManager::class.java)
        @Suppress("DEPRECATION")
        manager?.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS
      }
      Build.VERSION.SDK_INT >= Build.VERSION_CODES.P -> {
        packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
      }
      else -> false
    }
  }

  private fun authenticateWithBiometrics(
    title: String,
    subtitle: String,
    cancelText: String,
    result: MethodChannel.Result
  ) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
      result.success(
        mapOf(
          "authenticated" to false,
          "errorCode" to "unsupported",
          "errorMessage" to "当前 Android 版本不支持生物识别"
        )
      )
      return
    }

    val replied = AtomicBoolean(false)
    fun replyOnce(authenticated: Boolean, errorCode: String?, errorMessage: String?) {
      if (!replied.compareAndSet(false, true)) return
      runOnUiThread {
        result.success(
          mapOf(
            "authenticated" to authenticated,
            "errorCode" to errorCode,
            "errorMessage" to errorMessage
          )
        )
      }
    }

    try {
      val prompt = BiometricPrompt.Builder(this)
        .setTitle(title)
        .setSubtitle(subtitle)
        .setNegativeButton(cancelText, mainExecutor) { _, _ ->
          replyOnce(false, "cancelled", "已取消生物识别")
        }
        .build()

      val cancellationSignal = CancellationSignal()
      prompt.authenticate(
        cancellationSignal,
        mainExecutor,
        object : BiometricPrompt.AuthenticationCallback() {
          override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult?) {
            super.onAuthenticationSucceeded(authResult)
            replyOnce(true, null, null)
          }

          override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
            super.onAuthenticationError(errorCode, errString)
            replyOnce(false, "error_$errorCode", errString?.toString() ?: "生物识别验证失败")
          }
        }
      )
    } catch (e: Exception) {
      replyOnce(false, "exception", e.message ?: "无法调用生物识别")
    }
  }

  @Deprecated("Deprecated in Java")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    super.onActivityResult(requestCode, resultCode, data)
    if (requestCode != PICK_IMAGE_REQUEST_CODE) return

    val result = pendingResult
    pendingResult = null
    if (result == null) return

    val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
    if (uri == null) {
      result.success(null)
      return
    }

    Thread {
      try {
        val displayName = resolveDisplayName(uri) ?: "picked_${System.currentTimeMillis()}.jpg"
        val safeName = displayName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val outDir = File(cacheDir, "picked_images")
        if (!outDir.exists()) outDir.mkdirs()
        val outFile = File(outDir, "${System.currentTimeMillis()}_$safeName")
        contentResolver.openInputStream(uri)?.use { input ->
          FileOutputStream(outFile).use { output ->
            input.copyTo(output)
          }
        } ?: throw IllegalStateException("无法读取所选图片内容")

        runOnUiThread {
          result.success(
            mapOf(
              "path" to outFile.absolutePath,
              "name" to safeName
            )
          )
        }
      } catch (e: Exception) {
        runOnUiThread {
          result.error("READ_FAILED", e.message, null)
        }
      }
    }.start()
  }

  private fun resolveDisplayName(uri: Uri): String? {
    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
      ?.use { cursor ->
        if (cursor.moveToFirst()) {
          val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
          if (idx >= 0) return cursor.getString(idx)
        }
      }
    return uri.lastPathSegment
  }
}
