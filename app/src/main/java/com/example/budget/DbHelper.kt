package com.example.budget

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import java.time.LocalDate
import java.util.UUID

data class Acc(val id: Long, val name: String, val balance: Long, val digits: Int, val cur: String)
data class Cat(val id: Long, val name: String)
data class Tx(val date: String, val cat: String, val amount: Long, val digits: Int, val note: String)

class DbHelper(private val ctx: Context) : SQLiteOpenHelper(ctx, "budget.db", null, 1) {

    override fun onConfigure(db: SQLiteDatabase) {
        super.onConfigure(db)
        db.setForeignKeyConstraintsEnabled(true)
        db.execSQL("PRAGMA recursive_triggers=ON")
    }

    override fun onCreate(db: SQLiteDatabase) {
        val sb = StringBuilder()
        var inTrigger = false
        ctx.assets.open("schema.sql").bufferedReader().useLines { lines ->
            for (raw in lines) {
                val line = raw.trim()
                if (line.isEmpty() || line.startsWith("--") || line.startsWith("PRAGMA")) continue
                if (sb.isEmpty() && line.uppercase().startsWith("CREATE TRIGGER")) inTrigger = true
                sb.append(line).append('\n')
                val done = if (inTrigger) line.uppercase() == "END;" else line.endsWith(";")
                if (done) {
                    db.execSQL(sb.toString())
                    sb.setLength(0)
                    inTrigger = false
                }
            }
        }
        // بيانات أولية للتجربة
        db.execSQL("INSERT INTO currencies(id,name,minor_digits,is_base) VALUES(1,'USD',2,1)")
        db.execSQL("INSERT INTO accounts(id,name,currency_id,opening_minor) VALUES(1,'نقدي',1,100000)")
        db.execSQL("INSERT INTO accounts(id,name,currency_id,opening_minor) VALUES(2,'بنك',1,500000)")
        db.execSQL("INSERT INTO categories(id,name,kind) VALUES(1,'طعام','expense')")
        db.execSQL("INSERT INTO categories(id,name,kind) VALUES(2,'مواصلات','expense')")
        db.execSQL("INSERT INTO categories(id,name,kind) VALUES(3,'فواتير','expense')")
        db.execSQL("INSERT INTO categories(id,name,kind) VALUES(4,'راتب','income')")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {}

    fun accounts(): List<Acc> {
        val out = mutableListOf<Acc>()
        readableDatabase.rawQuery(
            "SELECT b.id,b.name,b.balance_minor,c.minor_digits,c.name " +
                "FROM account_balances b JOIN currencies c ON c.id=b.currency_id " +
                "JOIN accounts a ON a.id=b.id WHERE a.active=1 ORDER BY b.id", null
        ).use { c ->
            while (c.moveToNext()) out.add(Acc(c.getLong(0), c.getString(1), c.getLong(2), c.getInt(3), c.getString(4)))
        }
        return out
    }

    fun expenseCategories(): List<Cat> {
        val out = mutableListOf<Cat>()
        readableDatabase.rawQuery(
            "SELECT id,name FROM categories WHERE kind='expense' AND active=1 ORDER BY id", null
        ).use { c -> while (c.moveToNext()) out.add(Cat(c.getLong(0), c.getString(1))) }
        return out
    }

    fun recent(): List<Tx> {
        val out = mutableListOf<Tx>()
        readableDatabase.rawQuery(
            "SELECT t.tx_date,COALESCE(k.name,''),t.amount_minor,cu.minor_digits,COALESCE(t.note,'') " +
                "FROM live_tx t LEFT JOIN categories k ON k.id=t.category_id " +
                "JOIN accounts a ON a.id=t.account_id JOIN currencies cu ON cu.id=a.currency_id " +
                "ORDER BY t.id DESC LIMIT 10", null
        ).use { c ->
            while (c.moveToNext()) out.add(Tx(c.getString(0), c.getString(1), c.getLong(2), c.getInt(3), c.getString(4)))
        }
        return out
    }

    // النموذج الأولي يدعم الحسابات بالعملة الأساسية فقط (السعر = 1)
    fun addExpense(accountId: Long, categoryId: Long, amountMinor: Long, note: String) {
        val cv = ContentValues().apply {
            put("uid", UUID.randomUUID().toString())
            put("tx_date", LocalDate.now().toString())
            put("type", "expense")
            put("account_id", accountId)
            put("category_id", categoryId)
            put("amount_minor", amountMinor)
            put("rate_e6", 1000000)
            put("base_minor", amountMinor)
            put("note", note.ifBlank { null })
        }
        writableDatabase.insertOrThrow("transactions", null, cv)
    }
}
