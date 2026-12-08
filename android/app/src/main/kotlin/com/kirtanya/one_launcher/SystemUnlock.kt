package com.kirtanya.one_launcher

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import io.flutter.plugin.common.MethodChannel

/**
 * App lock's "Fingerprint or screen lock": Android's own unlock dialog (like WhatsApp's), never one
 * we draw. The system checks the fingerprint / face / PIN / pattern / password; we only get yes or
 * no. Framework BiometricPrompt (API 29+, no androidx.biometric needed); API 24–28 use the
 * keyguard's confirm-credential screen.
 */
object SystemUnlock {
    private const val REQ_CONFIRM = 61
    private var pending: MethodChannel.Result? = null
    private var cancel: CancellationSignal? = null

    /** The phone has a screen lock (PIN, pattern or password), so the dialog can be shown. */
    fun ready(context: Context): Boolean =
        (context.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isDeviceSecure

    fun ask(activity: Activity, title: String, result: MethodChannel.Result) {
        if (!ready(activity)) return result.success(false)
        finish(false) // a dialog still waiting (double tap on two apps) loses to the new one
        cancel?.cancel()
        pending = result
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val b = BiometricPrompt.Builder(activity).setTitle(title)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                b.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_WEAK or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
            } else {
                @Suppress("DEPRECATION")
                b.setDeviceCredentialAllowed(true)
            }
            val signal = CancellationSignal().also { cancel = it }
            b.build().authenticate(signal, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) = finish(true)
                // Cancelled, too many tries, or the user backed out. A single wrong finger is
                // onAuthenticationFailed: the dialog stays up and says so itself.
                override fun onAuthenticationError(code: Int, message: CharSequence) = finish(false)
            })
        } else {
            val km = activity.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            @Suppress("DEPRECATION")
            val intent = km.createConfirmDeviceCredentialIntent(title, null) ?: return finish(false)
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_CONFIRM)
        }
    }

    /** From MainActivity.onActivityResult (API 24–28 path). */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQ_CONFIRM) return false
        finish(resultCode == Activity.RESULT_OK)
        return true
    }

    private fun finish(ok: Boolean) {
        val r = pending ?: return
        pending = null
        cancel = null
        r.success(ok)
    }
}
