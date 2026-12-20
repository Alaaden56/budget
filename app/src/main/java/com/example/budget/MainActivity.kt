package com.example.budget

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import java.math.BigDecimal
import java.math.RoundingMode

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val db = DbHelper(this)
        setContent {
            MaterialTheme {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Surface(Modifier.fillMaxSize()) { Screen(db) }
                }
            }
        }
    }
}

fun fmt(minor: Long, digits: Int): String =
    BigDecimal(minor).movePointLeft(digits).setScale(digits).toPlainString()

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun Screen(db: DbHelper) {
    var accounts by remember { mutableStateOf(db.accounts()) }
    val cats = remember { db.expenseCategories() }
    var recent by remember { mutableStateOf(db.recent()) }
    var accId by remember { mutableStateOf(accounts.firstOrNull()?.id) }
    var catId by remember { mutableStateOf(cats.firstOrNull()?.id) }
    var amount by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var msg by remember { mutableStateOf("") }

    Column(
        Modifier.safeDrawingPadding().padding(16.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text("الميزانية", style = MaterialTheme.typography.headlineMedium)
        Text("الحسابات", style = MaterialTheme.typography.titleMedium)
        accounts.forEach { Text("${it.name}: ${fmt(it.balance, it.digits)} ${it.cur}") }
        HorizontalDivider()

        Text("إضافة مصروف", style = MaterialTheme.typography.titleMedium)
        OutlinedTextField(
            value = amount, onValueChange = { amount = it }, label = { Text("المبلغ") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true
        )
        Text("الحساب")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            accounts.forEach { a ->
                FilterChip(selected = accId == a.id, onClick = { accId = a.id }, label = { Text(a.name) })
            }
        }
        Text("الفئة")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            cats.forEach { c ->
                FilterChip(selected = catId == c.id, onClick = { catId = c.id }, label = { Text(c.name) })
            }
        }
        OutlinedTextField(value = note, onValueChange = { note = it }, label = { Text("ملاحظة (اختياري)") })
        Button(onClick = {
            val acc = accounts.firstOrNull { it.id == accId }
            val cid = catId
            val v = amount.replace(',', '.').trim().toBigDecimalOrNull()
            if (acc == null || cid == null || v == null || v.signum() <= 0) {
                msg = "تحقق من المبلغ والحساب والفئة"
            } else {
                try {
                    val minor = v.movePointRight(acc.digits).setScale(0, RoundingMode.HALF_UP).toLong()
                    db.addExpense(acc.id, cid, minor, note)
                    accounts = db.accounts()
                    recent = db.recent()
                    amount = ""; note = ""
                    msg = "تم الحفظ"
                } catch (e: Exception) {
                    msg = "خطأ: ${e.message}"
                }
            }
        }) { Text("حفظ المصروف") }
        if (msg.isNotEmpty()) Text(msg)

        HorizontalDivider()
        Text("آخر العمليات", style = MaterialTheme.typography.titleMedium)
        recent.forEach {
            Text("${it.date} | ${it.cat} | ${fmt(it.amount, it.digits)} ${if (it.note.isNotEmpty()) "| " + it.note else ""}")
        }
    }
}
