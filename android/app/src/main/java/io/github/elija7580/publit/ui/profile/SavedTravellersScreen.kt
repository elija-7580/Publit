// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.clickable
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.sherlane.ProfileApi
import io.github.elija7580.publit.sherlane.SavedTravellerDto
import io.github.elija7580.publit.sherlane.TravellerBody
import io.github.elija7580.publit.sherlane.TravellerType
import io.github.elija7580.publit.sherlane.profileProblemText
import io.github.elija7580.publit.ui.EmptyState
import io.github.elija7580.publit.ui.InkButton
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** The name of a traveller type, as the form and the list show it. */
private fun TravellerType.label(): String = when (this) {
    TravellerType.Adult -> L10n.t("Adult")
    TravellerType.Child -> L10n.t("Child")
    TravellerType.Infant -> L10n.t("Infant")
    TravellerType.Senior -> L10n.t("Senior")
    TravellerType.Youth -> L10n.t("Youth")
}

/** The text of a rule the form broke. */
private fun TravellerRules.Problem.text(): String = when (this) {
    TravellerRules.Problem.NAME -> L10n.t("Enter a name of 1 to 100 characters.")
    TravellerRules.Problem.BIRTH_DATE_REQUIRED -> L10n.t("Enter the birth date for a child or an infant.")
    TravellerRules.Problem.BIRTH_DATE_IN_FUTURE -> L10n.t("The birth date cannot be in the future.")
}

private fun parseBornOn(text: String?): LocalDate? = text?.let { runCatching { LocalDate.parse(it) }.getOrNull() }

/** Saved travellers: the list (up to nine), add, edit and delete with a confirmation. */
@Composable
fun SavedTravellersScreen(onBack: () -> Unit) {
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    var travellers by remember { mutableStateOf<List<SavedTravellerDto>>(emptyList()) }
    var loaded by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf<SavedTravellerDto?>(null) }
    var creating by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<SavedTravellerDto?>(null) }

    fun reload() {
        scope.launch {
            try {
                travellers = ProfileApi.travellers()
                loaded = true
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                problem = profileProblemText(e)
            }
        }
    }
    LaunchedEffect(Unit) { reload() }

    Column(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ProfileTopBar(L10n.t("Saved travellers"), onBack)
        problem?.let { Text(it, color = ink.danger, modifier = Modifier.padding(horizontal = 16.dp)) }
        if (loaded && travellers.isEmpty()) {
            EmptyState(L10n.t("Saved travellers"), icon = Icons.Filled.Delete, message = null)
        }
        LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            item("list") {
                InkCard {
                    Column {
                        travellers.forEachIndexed { i, t ->
                            if (i > 0) androidx.compose.material3.HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                            Row(Modifier.fillMaxWidth().clickable { editing = t }.padding(start = 16.dp, end = 4.dp, top = 12.dp, bottom = 12.dp),
                                verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text("${t.givenName} ${t.familyName}", fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = ink.ink)
                                    val born = parseBornOn(t.bornOn)?.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(L10n.locale))
                                    Text(listOfNotNull(t.type.label(), born).joinToString(" · "), fontSize = 14.sp, color = ink.muted)
                                }
                                IconButton(onClick = { deleting = t }) { Icon(Icons.Filled.Delete, L10n.t("Delete"), tint = ink.danger) }
                            }
                        }
                    }
                }
            }
            item("add") {
                Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(L10n.t("Up to 9 travellers"), fontSize = 13.sp, color = ink.muted)
                    InkButton(L10n.t("Add traveller"), Modifier.fillMaxWidth(), enabled = loaded && TravellerRules.canAdd(travellers.size)) { creating = true }
                }
            }
        }
    }

    if (creating || editing != null) {
        TravellerEditor(
            existing = editing,
            onDismiss = { creating = false; editing = null },
            onSaved = { creating = false; editing = null; reload() },
        )
    }

    deleting?.let { t ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            title = { Text(L10n.t("Delete this traveller?")) },
            text = { Text("${t.givenName} ${t.familyName}") },
            confirmButton = {
                TextButton({
                    val id = t.id
                    deleting = null
                    scope.launch {
                        try {
                            ProfileApi.deleteTraveller(id)
                            reload()
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            problem = profileProblemText(e)
                        }
                    }
                }) { Text(L10n.t("Delete"), color = ink.danger) }
            },
            dismissButton = { TextButton({ deleting = null }) { Text(L10n.t("Cancel")) } },
        )
    }
}

/** The form for a new or an existing traveller. The rules are [TravellerRules]; the server's own answer is shown too. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TravellerEditor(existing: SavedTravellerDto?, onDismiss: () -> Unit, onSaved: () -> Unit) {
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    var given by rememberSaveable { mutableStateOf(existing?.givenName.orEmpty()) }
    var family by rememberSaveable { mutableStateOf(existing?.familyName.orEmpty()) }
    var type by rememberSaveable { mutableStateOf(existing?.type ?: TravellerType.Adult) }
    var bornOn by remember { mutableStateOf(parseBornOn(existing?.bornOn)) }
    var showPicker by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var serverProblem by remember { mutableStateOf<String?>(null) }
    val today = LocalDate.now()
    val problems = TravellerRules.problems(given, family, type, bornOn, today)

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(L10n.t(if (existing == null) "Add traveller" else "Edit traveller")) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(given, { given = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    label = { Text(L10n.t("Given name")) })
                OutlinedTextField(family, { family = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    label = { Text(L10n.t("Family name")) }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text))
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TravellerType.entries.forEach { t ->
                        FilterChip(selected = type == t, onClick = { type = t }, label = { Text(t.label()) })
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    TextButton({ showPicker = true }) {
                        Text(bornOn?.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(L10n.locale))
                            ?: L10n.t("Born on"))
                    }
                    if (bornOn != null) TextButton({ bornOn = null }) { Text(L10n.t("Clear")) }
                }
                problems.forEach { Text(it.text(), color = ink.danger, fontSize = 13.sp) }
                serverProblem?.let { Text(it, color = ink.danger, fontSize = 13.sp) }
            }
        },
        confirmButton = {
            TextButton(enabled = !busy && problems.isEmpty(), onClick = {
                busy = true
                serverProblem = null
                val body = TravellerBody(given.trim(), family.trim(), bornOn?.toString(), type)
                scope.launch {
                    try {
                        if (existing == null) ProfileApi.addTraveller(body) else ProfileApi.updateTraveller(existing.id, body)
                        onSaved()
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        serverProblem = profileProblemText(e)
                    } finally {
                        busy = false
                    }
                }
            }) { Text(L10n.t("Save")) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(L10n.t("Cancel")) } },
    )

    if (showPicker) {
        val initialMillis = (bornOn ?: today).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
        val state = rememberDatePickerState(initialSelectedDateMillis = initialMillis)
        DatePickerDialog(
            onDismissRequest = { showPicker = false },
            confirmButton = {
                TextButton(onClick = {
                    state.selectedDateMillis?.let { bornOn = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate() }
                    showPicker = false
                }) { Text(L10n.t("Save")) }
            },
            dismissButton = { TextButton(onClick = { showPicker = false }) { Text(L10n.t("Cancel")) } },
        ) { DatePicker(state = state) }
    }
}
