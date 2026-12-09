package io.github.elija7580.publit.ui

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.Lightbulb
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.billing.SupportBilling
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Support

/** The wish list on publit.eu. Publit no longer reads it itself (it calls no server but ours): the card opens it in the browser. */
const val WISHES_PAGE = "https://publit.eu/wuensche/"

/**
 * "Publit is a community project": wishes and support, at the top of Settings and in What's new (WhatsNewSheet).
 * "Suggest features and vote" opens the wish list in the browser.
 */
@Composable
fun CommunityCard(onSupport: () -> Unit, modifier: Modifier = Modifier) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val onWishes = { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(WISHES_PAGE)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }; Unit }
    Surface(modifier.fillMaxWidth(), shape = RoundedCornerShape(16.dp), color = ink.fill) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Groups, null, Modifier.size(22.dp), tint = ink.ink)
                Spacer(Modifier.width(8.dp))
                Text(L10n.t("Publit is a community project"), fontWeight = FontWeight.Bold, fontSize = 17.sp)
            }
            Text(L10n.t("Vote for what comes next, or suggest your own idea. No account needed."), color = ink.muted, fontSize = 14.sp)
            InkButton(L10n.t("Suggest features and vote"), Modifier.fillMaxWidth(), icon = Icons.Filled.Lightbulb, onClick = onWishes)
            SoftButton(L10n.t("Support Publit"), Modifier.fillMaxWidth(), icon = Icons.Filled.FavoriteBorder, onClick = onSupport)
        }
    }
}

@Composable
private fun ScreenHeader(title: String, onBack: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
        Text(title, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
    }
}

/** Support Publit (SupportView on iOS): monthly first, one-time below. Unlocks nothing. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SupportScreen(onBack: () -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val state by SupportBilling.state.collectAsStateWithLifecycle()
    LaunchedEffect(Unit) { SupportBilling.load(context) }
    fun open(url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }

    @Composable
    fun Amount(o: SupportBilling.Offer) {
        val suggested = o.monthly && Support.parse(o.id)?.second == Support.SUGGESTED_MONTHLY_CENTS && state.activeMonthly == null
        val active = state.activeMonthly == o.id
        val strong = suggested || active
        Surface(Modifier.widthIn(min = if (o.monthly) 100.dp else 84.dp).heightIn(min = if (o.monthly) 58.dp else 46.dp)
            .clickable(enabled = state.purchasing == null && !active) { (context as? Activity)?.let { SupportBilling.buy(it, o) } },
            shape = RoundedCornerShape(12.dp), color = if (strong) ink.ink else ink.fill) {
            Column(Modifier.padding(horizontal = 14.dp, vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                if (state.purchasing == o.id) CircularProgressIndicator(Modifier.size(18.dp), color = if (strong) ink.onInk else ink.ink, strokeWidth = 2.dp)
                else Text(o.price, fontWeight = FontWeight.Bold, fontSize = if (o.monthly) 17.sp else 15.sp, color = if (strong) ink.onInk else ink.ink, maxLines = 1)
                if (o.monthly) Text(L10n.t(if (active) "Active" else "per month"), fontSize = 11.sp, color = if (strong) ink.onInk else ink.muted)
            }
        }
    }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        ScreenHeader(L10n.t("Support Publit"), onBack)
        LazyColumn(verticalArrangement = Arrangement.spacedBy(10.dp), contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = 24.dp)) {
            item {
                Surface(shape = RoundedCornerShape(14.dp), color = ink.surface) {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(Icons.Filled.Favorite, null, Modifier.size(36.dp), tint = Signature)
                        Text(L10n.t("Support Publit"), fontWeight = FontWeight.Bold, fontSize = 22.sp)
                        Text(L10n.t("Publit has no ads and no tracking. Your support pays for servers and keeps development going."), color = ink.muted, fontSize = 14.sp)
                        if (state.thanked || state.activeMonthly != null) {
                            val active = state.monthly.firstOrNull { it.id == state.activeMonthly }
                            Text(active?.let { L10n.f("Thank you! You support Publit with %@ a month.", it.price) } ?: L10n.t("Thank you for supporting Publit!"),
                                fontWeight = FontWeight.SemiBold)
                            if (active != null) TextButton({ open("https://play.google.com/store/account/subscriptions?sku=${active.id}&package=${context.packageName}") }) {
                                Text(L10n.t("Manage subscription"), color = ink.ink)
                            }
                        }
                    }
                }
            }
            when {
                !state.loaded -> item { Row(Modifier.fillMaxWidth().padding(24.dp), horizontalArrangement = Arrangement.Center) { LogoLoader() } }
                // Build without Google services: no store purchases, support goes through publit.eu.
                SupportBilling.webOnly -> item {
                    Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        TextButton({ open("https://publit.eu/unterstuetzen/") }) { Text(L10n.t("Also on publit.eu"), color = ink.ink, fontWeight = FontWeight.SemiBold) }
                    }
                }
                state.monthly.isEmpty() && state.oneTime.isEmpty() -> item {
                    Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(L10n.t("Support is not available right now."), color = ink.muted)
                        TextButton({ SupportBilling.load(context) }) { Text(L10n.t("Try again"), color = ink.ink) }
                    }
                }
                else -> {
                    if (state.monthly.isNotEmpty()) item {
                        Text(L10n.t("Monthly"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 16.dp, top = 8.dp, bottom = 6.dp))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) { state.monthly.forEach { Amount(it) } }
                        Text(L10n.t("Monthly support renews every month until you cancel it. Cancel it any time in Google Play."), color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp))
                    }
                    if (state.oneTime.isNotEmpty()) item {
                        Text(L10n.t("One-time"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 16.dp, top = 12.dp, bottom = 6.dp))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { state.oneTime.forEach { Amount(it) } }
                    }
                }
            }
            item {
                Text(L10n.t("Support unlocks nothing: every feature stays free for everyone."), color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(16.dp))
                TextButton({ open("https://publit.eu/privacy/") }) { Text(L10n.t("Privacy policy"), color = ink.ink) }
            }
        }
    }
}
