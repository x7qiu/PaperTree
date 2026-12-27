package io.github.x7qiu.papertree

import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope

class MainActivity : ComponentActivity() {
    private val model by viewModels<ReaderModel>()
    private val identity by lazy { Identity.getAuthorizationClient(this) }
    private var authorizing = false
    private var wifi = false
    private val callback =
        object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                runOnUiThread {
                    val now = model.wifi()
                    if (!wifi && now) model.resumeUpdates()
                    wifi = now
                }
            }

            override fun onLost(network: Network) {
                runOnUiThread { wifi = false }
            }
        }

    private val consent =
        registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) {
            authorizing = false
            val token =
                runCatching { identity.getAuthorizationResultFromIntent(it.data).accessToken }
                    .getOrNull()
            if (token.isNullOrBlank()) model.failedAuth() else model.authorized(token)
        }

    private fun connect(
        browse: Boolean,
        interactive: Boolean,
        update: Boolean = false,
        mode: RefreshMode = RefreshMode.Changes,
    ) {
        if (authorizing) {
            if (update)
                model.updater.fail(
                    "The current Google sign-in is still in progress. Retry shortly."
                )
            return
        }
        if (!update && (model.busy.isNotBlank() || model.refreshing || model.updater.state != null))
            return
        authorizing = true
        model.beginAuthorization(browse, update, mode)
        val request =
            AuthorizationRequest.builder().setRequestedScopes(listOf(Scope(Drive.SCOPE))).build()
        identity
            .authorize(request)
            .addOnSuccessListener { result ->
                val pending = result.pendingIntent
                val token = result.accessToken
                if (update && model.updater.state != UpdateState.Authorizing) {
                    authorizing = false
                    return@addOnSuccessListener
                }
                if (interactive && pending != null) {
                    consent.launch(IntentSenderRequest.Builder(pending).build())
                } else {
                    authorizing = false
                    if (!token.isNullOrEmpty()) model.authorized(token) else model.failedAuth()
                }
            }
            .addOnFailureListener {
                authorizing = false
                model.failedAuth()
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            PaperTree(
                model,
                checkUpdates = { connect(false, true, update = true) },
                fullRefresh = { connect(false, true, mode = RefreshMode.Full) },
            ) { browse ->
                connect(browse, true)
            }
        }
    }

    override fun onStart() {
        super.onStart()
        model.foreground = true
        wifi = model.wifi()
        requireNotNull(getSystemService(ConnectivityManager::class.java))
            .registerDefaultNetworkCallback(callback)
        if (model.rootId.value.isNotBlank() && model.folder == null && !authorizing) {
            if (model.shouldConnectOnStart) connect(false, false, mode = RefreshMode.Automatic)
            else model.resumeUpdates()
        }
    }

    override fun onStop() {
        model.foreground = false
        requireNotNull(getSystemService(ConnectivityManager::class.java))
            .unregisterNetworkCallback(callback)
        super.onStop()
    }
}
