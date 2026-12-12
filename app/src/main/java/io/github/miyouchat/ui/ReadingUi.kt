@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
package io.github.miyouchat.ui

import android.content.Context
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.NightsStay
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.miyouchat.data.Chat
import io.github.miyouchat.data.HistoryDates
import java.time.LocalDate

private object OpeningVerse {
    private var selected: List<String>? = null
    fun read(context: Context): List<String> = selected ?: context.assets.open("verses.txt").bufferedReader().useLines { lines ->
        lines.map { it.split('|') }.filter { it.size == 2 }.toList().random()
    }.also { selected = it }
}

@Composable internal fun Verse(centered: Boolean = false) {
    val context = LocalContext.current
    val verse = remember { OpeningVerse.read(context) }
    Row(Modifier.fillMaxWidth().padding(horizontal = if (centered) 0.dp else 20.dp, vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f),horizontalAlignment = if (centered) Alignment.CenterHorizontally else Alignment.Start) {
            Text(verse[0], fontFamily = FontFamily.Serif, fontSize = 16.sp, lineHeight = 25.sp,
                color = MaterialTheme.colorScheme.primary, textAlign = if (centered) TextAlign.Center else TextAlign.Start)
            Text(verse[1], Modifier.padding(top = 5.dp), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (!centered) Icon(Icons.Outlined.NightsStay, null, Modifier.size(34.dp), tint = MaterialTheme.colorScheme.primary.copy(alpha = .56f))
    }
}

@Composable internal fun RemarkDialog(chat: Chat, dismiss: () -> Unit, save: (String) -> Unit) {
    var draft by remember(chat.id) { mutableStateOf(chat.remark) }
    AlertDialog(onDismissRequest = dismiss, title = { Text("联系人备注") }, text = {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("原昵称  ${chat.name}", style = MaterialTheme.typography.bodyMedium)
            OutlinedTextField(draft, { if (it.codePointCount(0,it.length) <= 32) draft = it }, singleLine = true,
                label = { Text("备注名") }, placeholder = { Text(chat.name) },
                supportingText = { Text("仅本机当前账号可见，留空恢复原昵称") })
            if (draft.isNotEmpty()) TextButton(onClick = { draft = "" }) { Text("清空备注") }
        }
    },confirmButton = { TextButton(onClick = { save(draft.trim()); dismiss() }) { Text("保存") } },
        dismissButton = { TextButton(onClick = dismiss) { Text("取消") } })
}

@Composable internal fun JumpCalendar(initial: String, dismiss: () -> Unit, jump: (String) -> Unit) {
    val today = LocalDate.now()
    val todayMillis = requireNotNull(HistoryDates.pickerMillis(today.toString()))
    val density = LocalDensity.current
    val compact = LocalWindowInfo.current.containerSize.height < 600 * density.density || density.fontScale > 1.3f
    val picker = rememberDatePickerState(initialSelectedDateMillis = HistoryDates.pickerMillis(initial),
        initialDisplayMode = if (compact) DisplayMode.Input else DisplayMode.Picker,
        selectableDates = remember(today) {
            object : SelectableDates {
                override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= todayMillis
                override fun isSelectableYear(year: Int) = year <= today.year
            }
        })
    DatePickerDialog(onDismissRequest = dismiss,confirmButton = {
        TextButton(enabled = picker.selectedDateMillis != null, onClick = {
            picker.selectedDateMillis?.let { jump(HistoryDates.pickerDate(it)) }
            dismiss()
        }) { Text("跳转") }
    },dismissButton = { TextButton(onClick = dismiss) { Text("取消") } }) {
        DatePicker(picker,title = { Text("按日期跳转",Modifier.padding(start = 24.dp,top = 16.dp)) })
    }
}
