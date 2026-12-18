package com.example.vi_du

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.*
import android.content.res.Configuration
import android.text.SpannableString
import android.text.Spanned
import android.text.style.RelativeSizeSpan
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONObject
import java.util.Calendar

class BalanceWidget : WalletWidget(155, 155)
class TotalsWidget : WalletWidget(300, 60)
class OverviewWidget : WalletWidget(320, 175)

abstract class WalletWidget(private val fallbackWidth: Int, private val fallbackHeight: Int) : HomeWidgetProvider() {
    private val toggle = "com.example.vi_du.TOGGLE_PRIVACY"
    private fun prefs(c: Context) = c.getSharedPreferences("wallet_privacy", Context.MODE_PRIVATE)
    private fun snapshot(data: SharedPreferences) = runCatching {
        JSONObject(data.getString("wallet_snapshot_v1", "{}") ?: "{}")
    }.getOrDefault(JSONObject())

    private fun hidden(c: Context, id: Int, state: JSONObject): Boolean {
        val p = prefs(c)
        return if (p.getInt("revision$id", -1) == state.optInt("privacyRevision"))
            p.getBoolean("hidden$id", true) else state.optBoolean("hide", true)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != AppWidgetManager.ACTION_APPWIDGET_UPDATE || !intent.getBooleanExtra(toggle, false)) {
            return super.onReceive(context, intent)
        }
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, -1)
        val manager = AppWidgetManager.getInstance(context)
        if (manager.getAppWidgetInfo(id)?.provider != ComponentName(context, javaClass)) return
        val data = HomeWidgetPlugin.getData(context)
        val state = snapshot(data)
        prefs(context).edit().putBoolean("hidden$id", !hidden(context, id, state))
            .putInt("revision$id", state.optInt("privacyRevision")).apply()
        onUpdate(context, manager, intArrayOf(id), data)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val edit = prefs(context).edit()
        for (id in ids) edit.remove("hidden$id").remove("revision$id")
        edit.apply()
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        update(context, manager, id, options, snapshot(HomeWidgetPlugin.getData(context)))
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager,
                          appWidgetIds: IntArray, widgetData: SharedPreferences) {
        val state = snapshot(widgetData)
        for (id in appWidgetIds) update(context, appWidgetManager, id, appWidgetManager.getAppWidgetOptions(id), state)
    }

    @Suppress("DEPRECATION")
    private fun update(c: Context, m: AppWidgetManager, id: Int, opts: Bundle, state: JSONObject) {
        val masked = hidden(c, id, state)
        val sizes = if (Build.VERSION.SDK_INT >= 31)
            opts.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                ?.filter { it.width > 0 && it.height > 0 }?.distinct()?.take(16).orEmpty() else emptyList()
        fun render(w: Int, h: Int) = draw(c, id, state, masked, w, h)
        val views = if (Build.VERSION.SDK_INT >= 31 && sizes.isNotEmpty()) {
            RemoteViews(sizes.associateWith { render(it.width.toInt(), it.height.toInt()) })
        } else {
            fun dim(key: String, fallback: Int) = opts.getInt(key).takeIf { it > 0 } ?: fallback
            val width = dim(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, fallbackWidth)
            val height = dim(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
                dim(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, fallbackHeight))
            val portrait = render(width, height)
            val wide = dim(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, width)
            val short = dim(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, height)
            if (wide == width && short == height) portrait else RemoteViews(render(wide, short), portrait)
        }
        m.updateAppWidget(id, views)
    }

    private fun draw(c: Context, id: Int, state: JSONObject, masked: Boolean, width: Int, height: Int): RemoteViews {
        val bar = height < 102 || (width >= 260 && height < 112)
        val full = !bar && width >= 215
        val layout = when {
            bar -> R.layout.wallet_totals
            full -> R.layout.wallet_overview
            else -> R.layout.wallet_balance
        }
        val v = RemoteViews(c.packageName, layout)
        // Resolve day/night resources again when the launcher reapplies a RemoteViews.
        val night = c.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        fun tint(view: Int, color: Int) {
            if (Build.VERSION.SDK_INT >= 31) {
                v.setColor(view, "setTextColor", color)
            } else {
                val config = Configuration(c.resources.configuration)
                config.uiMode = (config.uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
                v.setTextColor(view, c.createConfigurationContext(config).getColor(color))
            }
        }
        val month = Calendar.getInstance().run { get(Calendar.YEAR)*100 + get(Calendar.MONTH)+1 }
        fun link(target: String) = HomeWidgetLaunchIntent.getActivity(c, MainActivity::class.java,
            Uri.parse("vidu://widget/$target"))
        fun show(key: Int, enabled: Boolean) = v.setViewVisibility(key, if (enabled) View.VISIBLE else View.GONE)
        fun field(name: String, title: Int, value: Int, monthly: Boolean = false) {
            val tone = when (name) {
                "income" -> R.color.wallet_income
                "expense" -> R.color.wallet_expense
                else -> null
            }
            tint(title, tone ?: R.color.wallet_muted)
            tint(value, tone ?: R.color.wallet_ink)
            val amount = when {
                masked -> "••••••"
                monthly && month != state.optInt("month") -> "0 ₫"
                else -> state.optString(name, "••••••")
            }
            val styled = SpannableString(amount)
            val unit = amount.lastIndexOf('₫')
            if (unit >= 0) styled.setSpan(RelativeSizeSpan(0.68f), unit, amount.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            v.setTextViewText(value, styled)
        }
        val intent = Intent(c, javaClass).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
            .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
            .putExtra(toggle, true)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, intArrayOf(id))
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
        v.setOnClickPendingIntent(R.id.eye, PendingIntent.getBroadcast(c, id, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        v.setImageViewResource(R.id.eye, if (masked) R.drawable.eye_off else R.drawable.eye)
        v.setContentDescription(R.id.eye, if (masked) "Hiện số tiền" else "Ẩn số tiền")
        v.setOnClickPendingIntent(R.id.wallet_root, link("overview"))
        fun px(dp: Int) = (dp*c.resources.displayMetrics.density).toInt()
        val pad = px((width / 19).coerceIn(10, 22))
        val vertical = px(if (bar) (height / 8).coerceIn(2, 16) else (height / 25).coerceIn(3, 13))
        v.setViewPadding(R.id.wallet_root, pad, vertical, pad, vertical)
        v.setViewPadding(R.id.assets_group, 0, 0, 0, px(if (bar) 0 else (height / 20).coerceIn(3, 16)))
        v.setViewPadding(R.id.eye, px(12), 0, 0, 0)
        if (Build.VERSION.SDK_INT >= 31) {
            v.setViewLayoutWidth(R.id.eye, if (width < 145) 34f else 42f, TypedValue.COMPLEX_UNIT_DIP)
        }
        show(R.id.brand, !bar || width >= 185)
        show(R.id.assets_group, state.optBoolean("assets", true))
        field("balance", R.id.assets_label, R.id.assets_value)
        tint(R.id.brand, R.color.wallet_brand)
        if (full) {
            val flows = state.optBoolean("flows", true)
            val buttons = state.optBoolean("buttons", true)
            val debt = state.optBoolean("debt", true)
            val net = state.optBoolean("net", true)
            show(R.id.flows, flows)
            show(R.id.extra, (debt || net) && (height >= 240 || !flows || !buttons))
            show(R.id.debt_group, debt)
            show(R.id.net_group, net)
            field("outstanding", R.id.debt_label, R.id.debt_value)
            field("afterPayoff", R.id.net_label, R.id.net_value)
            field("income", R.id.income_label, R.id.income_value, true)
            field("expense", R.id.expense_label, R.id.expense_value, true)
            show(R.id.actions, buttons)
            val side = px((width / 30).coerceIn(5, 15))
            val top = px((height / 43).coerceIn(1, 8))
            for (group in intArrayOf(R.id.income_group, R.id.expense_group)) {
                v.setViewPadding(group, side, top, side, top)
            }
            tint(R.id.income_action, R.color.wallet_income)
            tint(R.id.expense_action, R.color.wallet_expense)
            v.setOnClickPendingIntent(R.id.add_income, link("income"))
            v.setOnClickPendingIntent(R.id.add_expense, link("expense"))
        }
        return v
    }
}
